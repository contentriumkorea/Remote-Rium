#!/usr/bin/env python3
"""Create a short-lived Xcode signing project for a prebuilt universal app.

Keep the project, signing team and distribution logs in a local directory.
This generator never uploads an archive.
"""
import plistlib
import re
import subprocess
import sys
from pathlib import Path

source, target, team = sys.argv[1:4]
if not re.fullmatch('[A-Z0-9]{10}', team):
    raise SystemExit('Select a valid Apple Developer team')
app = Path(source).resolve()
plist = plistlib.loads((app/'Contents/Info.plist').read_bytes())
if (plist['CFBundleIdentifier'] != 'com.contentrium.remoterium' or
        plist['CFBundleExecutable'] != 'RemoteRium'):
    raise SystemExit('Unexpected app')
subprocess.run(['codesign', '--verify', '--strict', '--deep', '--all-architectures', app], check=True)
if set(subprocess.check_output(['/usr/bin/lipo', '-archs', app/'Contents/MacOS/RemoteRium']).split()) != {b'arm64', b'x86_64'}:
    raise SystemExit('Expected a universal macOS executable')
root = Path(target).resolve()
root.mkdir(mode=0o700, exist_ok=False)
project = root/'RemoteRium.xcodeproj'
project.mkdir()
subprocess.run(['ditto', '--noextattr', app/'Contents', root/'Bundle'], check=True)
objects = {}


def ref(k):
    return 'A1000000000000000000' + str(k).zfill(4)


def obj(k, isa, **kwargs):
    objects[ref(k)] = dict(isa=isa, **kwargs)
    return ref(k)


def config(i, settings):
    build = obj(i, 'XCBuildConfiguration', buildSettings=settings, name='Release')
    return obj(i+1, 'XCConfigurationList', buildConfigurations=[build],
               defaultConfigurationIsVisible='0', defaultConfigurationName='Release')


file = obj(2, 'PBXFileReference', explicitFileType='wrapper.application', includeInIndex='0',
           path='Remote Rium.app', sourceTree='BUILT_PRODUCTS_DIR')
products = obj(3, 'PBXGroup', children=[file], name='Products', sourceTree='<group>')
group = obj(4, 'PBXGroup', children=[products], sourceTree='<group>')
common = config(5, dict(MACOSX_DEPLOYMENT_TARGET='13.0', SDKROOT='macosx', ALWAYS_SEARCH_USER_PATHS='NO',
                        ONLY_ACTIVE_ARCH='NO', ARCHS='$(ARCHS_STANDARD)'))
specific = config(7, dict(
    PRODUCT_NAME='Remote Rium', EXECUTABLE_NAME='RemoteRium',
    PRODUCT_BUNDLE_IDENTIFIER=plist['CFBundleIdentifier'], DEVELOPMENT_TEAM=team,
    CODE_SIGN_STYLE='Automatic', CODE_SIGN_IDENTITY='Apple Development',
    INFOPLIST_FILE='Bundle/Info.plist', SKIP_INSTALL='NO', INSTALL_PATH='$(LOCAL_APPS_DIR)',
    ENABLE_HARDENED_RUNTIME='YES', ENABLE_APP_SANDBOX='NO', CODE_SIGN_INJECT_BASE_ENTITLEMENTS='NO',
    MARKETING_VERSION=plist['CFBundleShortVersionString'], CURRENT_PROJECT_VERSION=plist['CFBundleVersion'],
    ENABLE_USER_SCRIPT_SANDBOXING='YES', STRIP_INSTALLED_PRODUCT='NO', GENERATE_PKGINFO_FILE='YES'))
resources = sorted(p.name for p in (app/'Contents/Resources').iterdir() if p.is_file())
if not all(re.fullmatch('[A-Za-z0-9._-]+', n) for n in resources):
    raise SystemExit('Unexpected resource name')
src = '$(SRCROOT)/Bundle/Resources'
dst = '$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)'
phase = obj(9, 'PBXShellScriptBuildPhase', buildActionMask='2147483647', files=[],
            inputPaths=['$(SRCROOT)/Bundle/MacOS/RemoteRium', src] + [src+'/'+f for f in resources],
            outputPaths=['$(TARGET_BUILD_DIR)/$(EXECUTABLE_PATH)', dst] + [dst+'/'+f for f in resources],
            runOnlyForDeploymentPostprocessing='0', shellPath='/bin/sh', shellScript="""set -eu
/bin/cp "$SRCROOT/Bundle/MacOS/RemoteRium" "$TARGET_BUILD_DIR/$EXECUTABLE_PATH"
/usr/bin/ditto --noextattr "$SRCROOT/Bundle/Resources" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
""")
product = obj(10, 'PBXNativeTarget', buildConfigurationList=specific, buildPhases=[phase],
              buildRules=[], dependencies=[], name='RemoteRium', productName='Remote Rium',
              productReference=file, productType='com.apple.product-type.application')
attrs = dict(CreatedOnToolsVersion='16.2', ProvisioningStyle='Automatic', DevelopmentTeam=team)
obj(1, 'PBXProject', attributes=dict(LastUpgradeCheck='1620', TargetAttributes={product:attrs}),
    buildConfigurationList=common, compatibilityVersion='Xcode 14.0', developmentRegion='ko',
    hasScannedForEncodings='0', knownRegions=['ko', 'en', 'Base'], mainGroup=group,
    productRefGroup=products, projectDirPath='', projectRoot='', targets=[product])
(project/'project.pbxproj').write_bytes(plistlib.dumps(dict(
    archiveVersion='1', classes={}, objectVersion='56', objects=objects, rootObject=ref(1))))
for destination, name in [('export', 'ExportOptions'), ('upload', 'NotarizeOptions')]:
    (root/(name+'.plist')).write_bytes(plistlib.dumps(dict(
        method='developer-id', teamID=team, signingStyle='automatic', destination=destination,
        uploadSymbols=False, manageAppVersionAndBuildNumber=False)))

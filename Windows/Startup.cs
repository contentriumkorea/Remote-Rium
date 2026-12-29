using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;

namespace RemoteRium;

// Only the installer, after a fresh copy, can request the defaults. No flags are
// forwarded when the installer finds an existing app or the updater restarts it.
internal readonly record struct InstallPreferences(bool Receive, bool Login)
{
    internal static InstallPreferences? Parse(JsonElement e) =>
        e.Item("receive").ValueKind is JsonValueKind.True or JsonValueKind.False &&
        e.Item("login").ValueKind is JsonValueKind.True or JsonValueKind.False
            ? new(e.Flag("receive"), e.Flag("login")) : null;

    internal string[] Arguments(bool fresh)
    {
        if (!fresh) return [];
        var args = new List<string> { "--just-installed" };
        if (Receive) args.Add("--receive");
        if (Login) args.Add("--login-at-start");
        return args.ToArray();
    }

    internal static InstallPreferences? Selection(string[] args, bool installed, bool configured) =>
        installed && !configured && args.Contains("--just-installed")
            ? new(args.Contains("--receive"), args.Contains("--login-at-start")) : null;

    internal static bool Background(bool installed, string[] args) =>
        installed && args.Contains("--background");

    internal Access InitialAccess => Receive ? new Access("", Pending:true) : new Access("", Paused:true);
}

import Foundation

// Use only temporary, foreground Serve entries. Never clear any Serve/Funnel
// settings or take a port already used by another application.
struct ServeConfig {
    typealias Row = [String:Any]
    let rows:[Row]
    init(_ data:Data) throws {
        guard let base=try JSONSerialization.jsonObject(with:data) as? Row else {throw LookupError.invalid}
        var list=[base]
        if let active=base["Foreground"] {
            guard let group=active as? [String:Row] else {throw LookupError.invalid}
            list.append(contentsOf:group.values)
        }
        rows=list
    }
    func safe(_ port:Int)->Bool {
        rows.allSatisfy { row in
            guard let setting=row["AllowFunnel"] else {return true}
            guard let flags=setting as? [String:Bool] else {return false}
            return !flags.contains { $0.value && $0.key.hasSuffix(":\(port)") }
        }
    }
    func free(_ port:Int)->Bool {
        safe(port) && rows.allSatisfy { row in
            if let tcp=row["TCP"],(tcp as? Row)?["\(port)"] != nil || !(tcp is Row) {return false}
            if let web=row["Web"] {
                guard let entries=web as? Row else {return false}
                if entries.keys.contains(where:{$0.hasSuffix(":\(port)")}) {return false}
            }
            return true
        }
    }
    func owns(_ port:Int, _ name:String, _ target:String)->Bool {
        guard safe(port) else {return false}
        let found=rows.indices.filter { (rows[$0]["TCP"] as? Row)?["\(port)"] != nil }
        guard found.count==1,let i=found.first,i>0,
              let tcp=(rows[i]["TCP"] as? Row)?["\(port)"] as? Row else {return false}
        if port==80 {return tcp["TCPForward"] as? String == target}
        guard tcp["HTTPS"] as? Bool==true,
              let host=(rows[i]["Web"] as? Row)?["\(name):443"] as? Row,
              let root=(host["Handlers"] as? Row)?["/"] as? Row else {return false}
        return root["Proxy"] as? String == target
    }
}

final class MobileServe {
    let name:String
    private let addresses:[String]
    private let prefix=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
    private let lock=NSLock()
    private let gate=DispatchSemaphore(value:6)
    private let done=DispatchSemaphore(value:0)
    private var stopped=false
    private var https=false, short=false
    private var servers=[Wire]()
    private var keepers=[Process]()
    private var pipes=[Pipe]()
    private var failedAt:Double?
    init(_ name:String,_ addresses:[String]) {self.name=name;self.addresses=addresses}
    var ready:Bool {lock.withLock {https && !stopped}}
    var status:String {lock.withLock {
        if stopped {return "unavailable"}
        if !https {return "starting"}
        return short ? "both" : "https"
    }}
    var retry:Bool {lock.withLock {failedAt.map{Wire.now-$0>60} ?? false}}
    func stop() {
        lock.withLock {
            guard !stopped else {return}
            stopped=true
            servers.forEach { $0.stop() }
            // Closing the pipe releases only the subprocesses started by this instance.
            for pipe in pipes {try? pipe.fileHandleForWriting.close()}
            done.signal()
        }
    }
    private func config() throws -> ServeConfig {
        try ServeConfig(Network.cli(["serve","status","--json"]))
    }
    private func launch(_ listener:Wire,port:Int) throws -> String {
        guard let cli=Network.binaries.first(where: FileManager.default.isExecutableFile(atPath:)),
              try config().free(port) else {throw WireFailure.inaccessible}
        let local="127.0.0.1:\(listener.ephemeralPort)"
        let target=port==443 ? "http://\(local)/\(prefix)" : local
        let control=Pipe(),process=Process()
        // If the GUI crashes the pipe closes, so its temporary proxy cannot keep
        // pointing at a recycled local port. Arguments never enter shell syntax.
        process.executableURL=URL(fileURLWithPath:"/bin/sh")
        let supervise=#"""
        "$@" </dev/null &
        child=$!
        trap 'kill -TERM "$child" 2>/dev/null; wait "$child" 2>/dev/null; exit 0' EXIT
        IFS= read -r line || :
        """#
        process.arguments=["-c",supervise,"RemoteRium-Serve",cli,"serve",port==443 ? "--https=443" : "--tcp=80",
                           port==443 ? target : "tcp://"+target]
        process.environment=["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin",
                             "TERM":"dumb","LANG":"en_US.UTF-8","TAILSCALE_BE_CLI":"1"]
        process.standardInput=control
        process.standardOutput=FileHandle.nullDevice
        process.standardError=FileHandle.nullDevice
        try lock.withLock {
            guard !stopped else {throw WireFailure.inaccessible}
            try process.run()
            pipes.append(control);keepers.append(process);servers.append(listener)
        }
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval:0.14)
            guard process.isRunning, !lock.withLock({stopped}) else {throw WireFailure.inaccessible}
            if try config().owns(port,name,target) {return target}
        }
        try? control.fileHandleForWriting.close()
        throw WireFailure.timeout
    }
    typealias Receive = (MobileServe,Wire,String)throws -> Void
    private func accept(_ server:Wire,shortcut:Bool,_ receive:@escaping Receive) {
        DispatchQueue.global(qos:.utility).async { [self] in
            while server.live && ready {
                do {
                    let (wire,remote)=try server.accept()
                    guard remote=="127.0.0.1",ready,gate.wait(timeout:.now()) == .success else {
                        wire.stop();continue
                    }
                    DispatchQueue.global(qos:.userInitiated).async { [self] in
                        defer { wire.stop();gate.signal() }
                        do {
                            guard ready else {return}
                            let source=try wire.serveOpening(dns:name,prefix:shortcut ? nil : prefix,addresses:addresses)
                            if let source, !shortcut, ready {try receive(self,wire,source)}
                        } catch {return}
                    }
                } catch WireFailure.timeout {continue} catch {break}
            }
            if ready {done.signal()}
        }
    }
    func start(_ changed:@escaping () -> Void, receive:@escaping Receive) {
        DispatchQueue.global(qos:.utility).async { [self] in
            defer {
                stop()
                lock.withLock {failedAt=Wire.now}
                changed()
            }
            do {
                let endpoint=try Wire.proxyListener()
                let target=try launch(endpoint,port:443)
                lock.withLock {https=true}
                guard ready else {return}
                accept(endpoint,shortcut:false,receive)
                changed()
                var redirect:String?
                if let entry=try? Wire.proxyListener() {
                    if let dest=try? launch(entry,port:80) {
                        redirect=dest;lock.withLock{short=true}
                        accept(entry,shortcut:true,receive);changed()
                    } else {entry.stop()}
                }
                while ready && done.wait(timeout:.now()+12) == .timedOut {
                    let state=try config()
                    guard state.owns(443,name,target) else {return}
                    if let redirect,!state.owns(80,name,redirect) {return}
                }
            } catch {return}
        }
    }
}

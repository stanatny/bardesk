import Foundation

/// 仅随已签名主应用启动的私有 XPC 服务。每条消息的调用者均需通过系统签名校验。
@main
final class QuotaService: NSObject, NSXPCListenerDelegate, QuotaServiceProtocol {
    static func main() {
        let delegate = QuotaService()
        let listener = NSXPCListener.service()
        listener.delegate = delegate
        withExtendedLifetime(delegate) { listener.resume() }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let certificate = Bundle.main.infoDictionary?["BardeskClientCertificate"]
        guard let pin = try? QuotaWire.fingerprint(certificate) else { return false }
        connection.setCodeSigningRequirement("identifier \"com.stanatny.bardesk\" and certificate leaf = H\"\(pin)\"")
        connection.exportedInterface = NSXPCInterface(with: QuotaServiceProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func handshake(_ reply: @escaping (Int) -> Void) { reply(QuotaWire.version) }

    func perform(_ data: Data, reply: @escaping (Data) -> Void) {
        guard data.count <= QuotaWire.byteLimit,
              let request = try? JSONDecoder().decode(QuotaWire.Request.self, from: data)
        else { reply(Data()); return }
        Task {
            let result = await request.execute()
            reply((try? JSONEncoder().encode(result)) ?? Data())
        }
    }
}

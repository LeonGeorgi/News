import Foundation
import Network

enum Loopback {
    enum Event {
        case ready(URL)
        case callback(URLComponents)
    }

    // Keep the listener alive only while the sign-in sheet is waiting for a callback.
    static func listen(state: String) throws -> AsyncThrowingStream<Event, Error> {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        return AsyncThrowingStream { stream in
            stream.onTermination = { _ in listener.cancel() }
            listener.stateUpdateHandler = { status in
                switch status {
                case .ready:
                    if let port = listener.port {
                        stream.yield(.ready(URL(string: "http://127.0.0.1:\(port.rawValue)/auth/callback")!))
                    }
                case .failed(let error): stream.finish(throwing: error)
                default: break
                }
            }
            listener.newConnectionHandler = { connection in
                connection.start(queue: .main)
                receive(connection, state: state) { callback in
                    stream.yield(.callback(callback))
                    stream.finish()
                }
            }
            listener.start(queue: .main)
        }
    }

    private static func receive(_ connection: NWConnection, state: String, buffer: Data = Data(),
                                done: @escaping (URLComponents) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { chunk, _, ended, error in
            guard let chunk, error == nil else { connection.cancel(); return }
            let data = buffer + chunk
            let request = String(decoding: data, as: UTF8.self)
            if !request.contains("\r\n"), !ended, data.count < 16384 {
                receive(connection, state: state, buffer: data, done: done)
                return
            }
            let parts = request.prefix(while: { !$0.isNewline }).split(separator: " ")
            guard parts.count == 3, parts[0] == "GET",
                  let callback = URLComponents(string: String(parts[1])),
                  callback.path == "/auth/callback", callback.query("state") == state else {
                connection.cancel()
                return
            }
            let reply = "HTTP/1.1 200 OK\r\nCache-Control: no-store\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in
                connection.cancel()
                done(callback)
            })
        }
    }
}

extension URLComponents {
    func query(_ key: String) -> String? {
        queryItems?.first { $0.name == key }?.value
    }
}

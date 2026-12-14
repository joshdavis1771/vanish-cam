import CoreGraphics
import Foundation
import ImageIO
import Network
import UniformTypeIdentifiers

final class OutputServer {
    static let port: UInt16 = 48731
    static let address = "http://127.0.0.1:\(port)/obs"

    private let queue = DispatchQueue(label: "Vanish.output")
    private var listener: NWListener?
    private var clients = [UUID: Client]()
    private var previousImage: CGImage?
    private var previousFrame: Data?
    private let submission = NSLock()
    private var framePending = false

    private final class Client {
        let connection: NWConnection
        var request = Data()
        var streaming = false
        var sending = false

        init(_ connection: NWConnection) {
            self.connection = connection
        }
    }

    func start(report: @escaping (String) -> Void) {
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(
                host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!
            )
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: report("Feed ready")
                case .failed(let error): report("Feed unavailable · \(error.localizedDescription)")
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: queue)
        } catch {
            report("Feed unavailable · \(error.localizedDescription)")
        }
    }

    func offer(_ image: CGImage) {
        submission.lock()
        guard !framePending else {
            submission.unlock()
            return
        }
        framePending = true
        submission.unlock()
        queue.async {
            defer {
                self.submission.lock()
                self.framePending = false
                self.submission.unlock()
            }
            let ready = self.clients.filter { $0.value.streaming && !$0.value.sending }
            guard !ready.isEmpty else { return }
            if self.previousImage !== image || self.previousFrame == nil {
                self.previousFrame = Self.encode(image)
                self.previousImage = image
            }
            guard let frame = self.previousFrame else { return }
            for (id, client) in ready {
                self.send(frame, to: client, id: id)
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        guard clients.count < 12 else {
            connection.cancel()
            return
        }
        let id = UUID()
        let client = Client(connection)
        clients[id] = client
        connection.start(queue: queue)
        read(client, id: id)
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard self?.clients[id]?.streaming == false else { return }
            self?.remove(id)
        }
    }

    private func read(_ client: Client, id: UUID) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) {
            [weak self, weak client] data, _, complete, error in
            guard let self, let client, self.clients[id] != nil else { return }
            guard error == nil, let data, !data.isEmpty else {
                self.remove(id)
                return
            }
            client.request.append(data)
            guard client.request.count <= 8192 else {
                self.remove(id)
                return
            }
            if client.request.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.respond(to: client, id: id)
            } else if complete {
                self.remove(id)
            } else {
                self.read(client, id: id)
            }
        }
    }

    private func respond(to client: Client, id: UUID) {
        let lines = String(decoding: client.request, as: UTF8.self).components(separatedBy: "\r\n")
        let request = lines.first?.split(separator: " ") ?? []
        let host = lines.first { $0.lowercased().hasPrefix("host:") }?
            .dropFirst(5).trimmingCharacters(in: .whitespaces).lowercased()
        guard request.count == 3, request[0] == "GET",
              host == "127.0.0.1:\(Self.port)" || host == "localhost:\(Self.port)",
              !lines.contains(where: {
                  $0.lowercased() == "sec-fetch-site: cross-site"
              }) else {
            finish("403 Forbidden", body: "Access denied", to: client, id: id)
            return
        }
        let path = request[1].split(separator: "?", maxSplits: 1).first
        switch path {
        case "/video":
            client.streaming = true
            let header = "HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=vanish-frame\r\nCache-Control: no-store\r\nCross-Origin-Resource-Policy: same-origin\r\nConnection: close\r\n\r\n"
            send(Data(header.utf8), to: client, id: id)
            client.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) {
                [weak self] _, _, _, _ in self?.remove(id)
            }
        case "/", "/obs":
            finish("200 OK", body: Self.page, to: client, id: id)
        default:
            finish("404 Not Found", body: "Feed not found", to: client, id: id)
        }
    }

    private func send(_ data: Data, to client: Client, id: UUID) {
        client.sending = true
        client.connection.send(content: data, completion: .contentProcessed { [weak self, weak client] error in
            client?.sending = false
            if error != nil { self?.remove(id) }
        })
    }

    private func finish(_ status: String, body: String, to client: Client, id: UUID) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nCross-Origin-Resource-Policy: same-origin\r\nX-Frame-Options: DENY\r\nConnection: close\r\n\r\n"
        client.connection.send(content: Data((header + body).utf8), isComplete: true,
                               completion: .contentProcessed { [weak self] _ in self?.remove(id) })
    }

    private func remove(_ id: UUID) {
        clients.removeValue(forKey: id)?.connection.cancel()
        if clients.isEmpty {
            previousImage = nil
            previousFrame = nil
        }
    }

    private static func encode(_ image: CGImage) -> Data? {
        let jpeg = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image,
                                   [kCGImageDestinationLossyCompressionQuality: 0.83] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        var result = Data("--vanish-frame\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpeg.length)\r\n\r\n".utf8)
        result.append(jpeg as Data)
        result.append(Data("\r\n".utf8))
        return result
    }

    private static let page = """
    <!doctype html><html lang="en"><meta charset="utf-8"><title>Vanish Cam Feed</title>
    <style>html,body{margin:0;width:100%;height:100%;background:#101018;overflow:hidden}
    img{width:100%;height:100%;display:block;object-fit:contain}</style>
    <img id="feed" alt="">
    <script>
    const feed = document.getElementById('feed');
    feed.onerror = () => setTimeout(connect, 800);
    function connect() { feed.src = '/video?' + Date.now(); }
    connect();
    </script></html>
    """
}

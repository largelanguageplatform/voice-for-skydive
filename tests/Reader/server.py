"""Stand-in for the speech API: streams two seconds of silence to the right key."""
import http.server, json, sys, time

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        good = {"gender": "male", "response_format": "pcm", "stream": True}
        assert {k: body[k] for k in good} == good and set(body) == {*good, "input", "language"}, body
        if self.headers["Authorization"] != "Bearer test-key":
            error = json.dumps({"error": {"message": "A valid API credential is required."}}).encode()
            self.send_response(401)
            self.send_header("Content-Length", str(len(error)))
            self.end_headers()
            self.wfile.write(error)
            return
        self.send_response(200)
        self.send_header("Content-Type", "audio/pcm")
        self.send_header("X-Llynx-Sample-Rate", "24000")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()
        for piece in range(20):
            self.wfile.write(b"12c1\r\n" + bytes(4801) + b"\r\n" if piece % 2 else b"12bf\r\n" + bytes(4799) + b"\r\n")
            self.wfile.flush()
            time.sleep(0.05)
        self.wfile.write(b"0\r\n\r\n")

    def log_message(self, *_): pass

class Server(http.server.ThreadingHTTPServer):
    def handle_error(self, request, address):
        if not isinstance(sys.exc_info()[1], ConnectionError):  # The app hangs up when it stops.
            super().handle_error(request, address)

server = Server(("127.0.0.1", 0), Handler)
print(server.server_port, flush=True)
server.serve_forever()

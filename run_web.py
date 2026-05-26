import http.server
import socketserver
import webbrowser
import sys

PORT = 8000
Handler = http.server.SimpleHTTPRequestHandler

class MyHandler(Handler):
    # Disable caching for easier development/testing
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store, no-cache, must-revalidate')
        return super().end_headers()

def main():
    print(f"Starting TERCOMP Web Server at http://localhost:{PORT}")
    print("Press Ctrl+C to stop the server.")
    
    # Auto open browser
    webbrowser.open(f"http://localhost:{PORT}/index.html")
    
    socketserver.TCPServer.allow_reuse_address = True
    try:
        with socketserver.TCPServer(("", PORT), MyHandler) as httpd:
            httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nServer stopped. Exiting.")
        sys.exit(0)

if __name__ == "__main__":
    main()

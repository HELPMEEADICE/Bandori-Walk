"""Loopback QA server. Deploy dist/web itself on any HTTPS static host."""
from http.server import SimpleHTTPRequestHandler,ThreadingHTTPServer
import re,sys
from pathlib import Path
from functools import partial
class Static(SimpleHTTPRequestHandler):
    def log_message(self,*args):pass
    def end_headers(self):
        self.send_header('Cross-Origin-Opener-Policy','same-origin')
        self.send_header('Cross-Origin-Embedder-Policy','require-corp')
        self.send_header('Cross-Origin-Resource-Policy','same-origin')
        self.send_header('Cache-Control','public,max-age=31536000,immutable' if self.path.startswith('/blocks/') else 'no-cache')
        super().end_headers()
    def guess_type(self,path):
        if path.endswith('.js'):return 'text/javascript'
        if path.endswith('.wasm'):return 'application/wasm'
        return super().guess_type(path)
    def send_head(self):
        self.remaining=None
        r=re.fullmatch(r'bytes=(\d+)-(\d*)',self.headers.get('Range',''))
        path=Path(self.translate_path(self.path))
        if not r or not path.is_file():return super().send_head()
        n=path.stat().st_size
        start,end=int(r[1]),min(int(r[2] or n-1),n-1)
        if not 0<=start<=end:
            self.send_error(416)
            return
        self.remaining=end-start+1
        self.send_response(206)
        self.send_header('Content-Range',f'bytes {start}-{end}/{n}')
        self.send_header('Content-Length',str(self.remaining))
        self.send_header('Content-Type',self.guess_type(str(path)))
        self.end_headers()
        f=path.open('rb')
        f.seek(start)
        return f
    def copyfile(self,src,dst):
        if self.remaining is None:return super().copyfile(src,dst)
        dst.write(src.read(self.remaining))
if __name__=='__main__':
    ThreadingHTTPServer(('127.0.0.1',int(sys.argv[1]) if len(sys.argv)>1 else 8120),partial(Static,directory='dist/web')).serve_forever()

import socket,threading,sys
def serve(port,name):
    s=socket.socket();s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);s.bind(('127.0.0.1',port));s.listen(50)
    def h(c):
        try:
            c.recv(262);c.sendall(b'\5\0');r=c.recv(262)
            c.sendall(b'\5\0\0\1\0\0\0\0\0\0')
            c.recv(4096)
            b=name.encode();c.sendall(b'HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: %d\r\n\r\n'%len(b)+b)
        except Exception: pass
        finally: c.close()
    while 1:
        c,_=s.accept();threading.Thread(target=h,args=(c,),daemon=True).start()
threading.Thread(target=serve,args=(21001,'SINGAPORE')).start();serve(21002,'GERMANY')

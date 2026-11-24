import socket,threading,struct,sys,numpy as np,onnxruntime as ort
P='/home/claude/proj/models_src/tajweed_v2_hafs_int8.onnx'
port=int(sys.argv[1]); srv=socket.socket(); srv.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); srv.bind(('127.0.0.1',port)); srv.listen(8)
def rd(c,n):
    b=b''
    while len(b)<n:
        x=c.recv(n-len(b))
        if not x: raise EOFError
        b+=x
    return b
def serve(c):
    o=ort.SessionOptions(); o.intra_op_num_threads=1; o.inter_op_num_threads=1
    s=ort.InferenceSession(P,o,providers=['CPUExecutionProvider'])
    try:
        while True:
            t=struct.unpack('<i',rd(c,4))[0]; m=np.frombuffer(rd(c,80*t*4),dtype=np.float32).reshape(1,80,t)
            lp=s.run(None,{'mel':m})[0][0].astype(np.float32)
            c.sendall(struct.pack('<i',lp.shape[0])+lp.tobytes())
    except EOFError: pass
while True:
    c,_=srv.accept(); threading.Thread(target=serve,args=(c,),daemon=True).start()

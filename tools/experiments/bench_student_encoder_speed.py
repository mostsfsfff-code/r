"""Speed proxy: a Whisper-base-style encoder (6 layers, d=512, ffn 2048, 8 heads) with a 43-class CTC head, random weights,
exported to ONNX and dynamically int8-quantised exactly like the shipped q8 model. Only speed is meaningful here (not accuracy)."""
import numpy as np, onnx, onnxruntime as ort, time, sys
from onnx import helper as H, TensorProto as TP, numpy_helper as NH
from onnxruntime.quantization import quantize_dynamic, QuantType
D,FF,NH_,NL,V=int(sys.argv[1]),int(sys.argv[2]),int(sys.argv[3]),int(sys.argv[4]),43
rng=np.random.default_rng(0); nodes=[]; inits=[]
def W(name,*shape,scale=0.02): inits.append(NH.from_array((rng.standard_normal(shape)*scale).astype('float32'),name)); return name
def C(name,val,dt='int64'): inits.append(NH.from_array(np.array(val,dtype=dt),name)); return name
def N(op,ins,outs,**kw): nodes.append(H.make_node(op,ins,outs,**kw)); return outs[0]
# conv stem on [1,80,T]
x=N('Conv',['mel',W('c1w',D,80,3),W('c1b',D)],['c1'],pads=[1,1],kernel_shape=[3]); x=N('Gelu',[x],['g1'])
x=N('Conv',[x,W('c2w',D,D,3),W('c2b',D)],['c2'],pads=[1,1],strides=[2],kernel_shape=[3]); x=N('Gelu',[x],['g2'])
x=N('Transpose',[x],['x0'],perm=[0,2,1])          # [1,T/2,D]
dh=D//NH_
for l in range(NL):
    p=f'l{l}_'
    ln=N('LayerNormalization',[x,W(p+'g1',D,scale=1.0),W(p+'b1',D)],[p+'ln1'],axis=-1)
    q=N('MatMul',[ln,W(p+'wq',D,D)],[p+'q']); k=N('MatMul',[ln,W(p+'wk',D,D)],[p+'k']); v=N('MatMul',[ln,W(p+'wv',D,D)],[p+'v'])
    def heads(t,nm,perm):
        r=N('Reshape',[t,C(nm+'s',[0,-1,NH_,dh])],[nm+'r']); return N('Transpose',[r],[nm+'t'],perm=perm)
    qh=heads(q,p+'qh',[0,2,1,3]); kh=heads(k,p+'kh',[0,2,3,1]); vh=heads(v,p+'vh',[0,2,1,3])
    s=N('MatMul',[qh,kh],[p+'sc']); s=N('Mul',[s,C(p+'sf',1/np.sqrt(dh),'float32')],[p+'scs']); s=N('Softmax',[s],[p+'sm'],axis=-1)
    a=N('MatMul',[s,vh],[p+'ao']); a=N('Transpose',[a],[p+'at'],perm=[0,2,1,3]); a=N('Reshape',[a,C(p+'as',[0,-1,D])],[p+'ar'])
    a=N('MatMul',[a,W(p+'wo',D,D)],[p+'ap']); x=N('Add',[x,a],[p+'res1'])
    ln2=N('LayerNormalization',[x,W(p+'g2',D,scale=1.0),W(p+'b2',D)],[p+'ln2'],axis=-1)
    f=N('MatMul',[ln2,W(p+'f1',D,FF)],[p+'ff1']); f=N('Gelu',[f],[p+'ffg']); f=N('MatMul',[f,W(p+'f2',FF,D)],[p+'ff2']); x=N('Add',[x,f],[p+'res2'])
x=N('LayerNormalization',[x,W('gf',D,scale=1.0),W('bf',D)],['lnf'],axis=-1)
N('MatMul',[x,W('head',D,V)],['logits'])
g=H.make_graph(nodes,'enc',[H.make_tensor_value_info('mel',TP.FLOAT,[1,80,'t'])],[H.make_tensor_value_info('logits',TP.FLOAT,[1,'f',V])],inits)
m=H.make_model(g,opset_imports=[H.make_opsetid('',20)]); m.ir_version=10
m=onnx.shape_inference.infer_shapes(m); onnx.save(m,'/tmp/student_fp32.onnx'); quantize_dynamic('/tmp/student_fp32.onnx','/tmp/student_q8.onnx',weight_type=QuantType.QInt8,extra_options={'DefaultTensorType':TP.FLOAT})
import os; print('size MB',os.path.getsize('/tmp/student_q8.onnx')/1e6)
def bench(sess,feed,n=3):
    sess.run(None,feed); t=time.time()
    for _ in range(n): sess.run(None,feed)
    return (time.time()-t)/n
so=ort.SessionOptions(); so.intra_op_num_threads=1
s1=ort.InferenceSession('/tmp/student_q8.onnx',so,providers=['CPUExecutionProvider'])
s0=ort.InferenceSession('/home/claude/model/muaalem_q8.onnx',so,providers=['CPUExecutionProvider'])
for sec in (2,4,8,16):
    mel=np.random.randn(1,80,sec*100).astype('float32'); feats=np.random.randn(1,sec*50,160).astype('float32')
    a=bench(s1,{'mel':mel}); b=bench(s0,{'input_features':feats})
    print(f'{sec:>2}s audio: student {a:.3f}s ({a/sec:.3f}/s)  current-model {b:.3f}s ({b/sec:.3f}/s)  speedup x{b/a:.1f}')

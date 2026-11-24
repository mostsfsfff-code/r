"""Replace the two ConvInteger blocks of tajweed-v2 (ORT <=1.23 on Android has no int8-weight ConvInteger kernel) by float Conv with
dequantised weights.  Only the two stem convolutions change (≈50 MMAC per audio second); all MatMul layers stay int8."""
import sys, onnx, numpy as np
from onnx import helper as H, numpy_helper as NH
src, dst = sys.argv[1], sys.argv[2]
m = onnx.load(src); g = m.graph
nodes = list(g.node)
init = {i.name: i for i in g.initializer}
by_out = {o: n for n in nodes for o in n.output}
users = {}
for n in nodes:
    for i in n.input: users.setdefault(i, []).append(n)
remove, add_nodes, drop_init = set(), [], set()
def only_user(t):
    u = users.get(t, []); assert len(u) == 1, (t, [x.name for x in u]); return u[0]
for conv in [n for n in nodes if n.op_type == 'ConvInteger']:
    dql = by_out[conv.input[0]]; assert dql.op_type == 'DynamicQuantizeLinear'
    x = dql.input[0]
    wq, wzp = init[conv.input[1]], init[conv.input[3]]
    base = conv.input[1].replace('.weight_quantized', '')
    wsc = init[base + '.weight_scale']
    wf = (NH.to_array(wq).astype(np.float32) - NH.to_array(wzp).astype(np.float32)) * NH.to_array(wsc).astype(np.float32)
    cast = only_user(conv.output[0]); mul = only_user(cast.output[0]); add = only_user(mul.output[0])
    assert (cast.op_type, mul.op_type, add.op_type) == ('Cast', 'Mul', 'Add')
    scales_mul = by_out[mul.input[1]] if mul.input[1] in by_out else None
    bias_rs = by_out[add.input[1]]; assert bias_rs.op_type == 'Reshape'
    bias_name = bias_rs.input[0]
    attrs = {a.name: H.get_attribute_value(a) for a in conv.attribute}
    wname = base + '.weight_float'
    g.initializer.append(NH.from_array(wf, wname))
    newn = H.make_node('Conv', [x, wname, bias_name], [add.output[0]], name=conv.name.replace('Conv_quant', 'Conv_float'),
                       **{k: v for k, v in attrs.items() if k in ('pads', 'strides', 'dilations', 'group', 'kernel_shape', 'auto_pad')})
    if 'kernel_shape' not in attrs: newn.attribute.extend([H.make_attribute('kernel_shape', list(wf.shape[2:]))])
    remove |= {id(conv), id(dql), id(cast), id(mul), id(add), id(bias_rs)} | ({id(scales_mul)} if scales_mul else set())
    add_nodes.append((conv, newn))
    drop_init |= {conv.input[1], conv.input[3], base + '.weight_scale'}
    for t in dql.output[1:]: assert all(id(u) in remove or u is scales_mul or u is conv for u in users.get(t, [])), t
new_nodes = []
repl = {id(c): n for c, n in add_nodes}
for n in nodes:
    if id(n) in repl: new_nodes.append(repl[id(n)])
    elif id(n) not in remove: new_nodes.append(n)
del g.node[:]; g.node.extend(new_nodes)
used = {i for n in g.node for i in n.input}
keep = [i for i in g.initializer if i.name in used or i.name in {o.name for o in g.output}]
del g.initializer[:]; g.initializer.extend(keep)
onnx.checker.check_model(m); onnx.save(m, dst)
print('ConvInteger left:', sum(n.op_type == 'ConvInteger' for n in g.node), 'Conv:', sum(n.op_type == 'Conv' for n in g.node), 'removed init:', len(drop_init))

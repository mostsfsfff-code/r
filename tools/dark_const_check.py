"""Guard for the night mode: a palette colour is a GETTER (it follows AppDarkMode), and a getter is not a compile-time constant.
Any `const` widget / style / literal that contains one, and any `static const` declaration whose value is one, would not compile (and
there is no Dart compiler in the test environment). This finds them.

    python tools/dark_const_check.py        -> prints the violations (none expected)
"""
import glob
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
def strip_sc(t):
    out=[];i=0;n=len(t)
    while i<n:
        c=t[i]
        if t.startswith('//',i):
            j=t.find('\n',i); j=n if j<0 else j; out.append(' '*(j-i)); i=j
        elif t.startswith('/*',i):
            j=t.find('*/',i); j=n if j<0 else j+2; out.append(re.sub(r'[^\n]',' ',t[i:j])); i=j
        elif c in "'\"":
            q=c; j=i+1
            while j<n and t[j]!=q:
                if t[j]=='\\': j+=1
                j+=1
            out.append(q+(' '*(j-i-1))+q); i=j+1
        else: out.append(c); i+=1
    r=''.join(out); assert len(r)==n; return r
CTOR=re.compile(r'\bconst\s+(?:<[^;{}()]*>\s*)?[A-Za-z_][\w.]*(?:<[^;{}()]*>)?\s*$')
LIT=re.compile(r'\bconst\s*(?:<[^;{}()\[\]]*>)?\s*$')
def const_kw_before(t,i):
    """if the bracket at i opens a 'const ...' expression return the index of the 'const' keyword"""
    pre=t[max(0,i-120):i]; base=max(0,i-120)
    c=t[i]
    m=(CTOR.search(pre) if c=='(' else LIT.search(pre))
    if not m and c in '[{':
        m=LIT.search(pre)
    if m:
        k=pre.rfind('const',m.start()); return base+m.start()+ (m.group(0).index('const'))
    return None
def chain(t,pos):
    depth=0;i=pos-1;res=[]
    while i>=0:
        c=t[i]
        if c in ')]}': depth+=1
        elif c in '([{':
            if depth==0:
                k=const_kw_before(t,i)
                if k is not None: res.append(k)
            else: depth-=1
        elif c==';' and depth==0: break
        i-=1
    return res



def getter_tokens():
    """Class.member for every `static T get member` of lib/ (palettes, AppColors, RafiqTypography, ...)."""
    toks = set()
    for f in glob.glob(str(ROOT / "lib/**/*.dart"), recursive=True):
        t = strip_sc(open(f, encoding="utf-8").read())
        for m in re.finditer(r"static\s+[\w<>?,.\s]+?\s+get\s+(\w+)\s*(?:=>|\{)", t):
            cls = re.findall(r"\b(?:class|extension|mixin)\s+(\w+)", t[:m.start()])
            if cls:
                toks.add((cls[-1], m.group(1)))
    return toks


def violations():
    toks = getter_tokens()
    rx = re.compile("|".join(r"\b%s\.%s\b" % (c, n) for c, n in sorted(toks)))
    out = []
    for f in sorted(glob.glob(str(ROOT / "lib/**/*.dart"), recursive=True)):
        raw = open(f, encoding="utf-8").read()
        t = strip_sc(raw)
        for m in rx.finditer(t):
            j = max(t.rfind(";", 0, m.start()), t.rfind("}", 0, m.start()), t.rfind("{", 0, m.start()))
            head = t[j + 1:m.start()]
            in_const_decl = re.search(r"\bconst\s+[\w<>?,.\s]+\s+\w+\s*=", head) is not None
            if chain(t, m.start()) or in_const_decl:
                ls = t.rfind("\n", 0, m.start()) + 1
                out.append("%s: %s" % (pathlib.Path(f).relative_to(ROOT), raw[ls:t.find("\n", m.start())].strip()[:100]))
    return out


if __name__ == "__main__":
    v = violations()
    print("\n".join(v) or "no violations")

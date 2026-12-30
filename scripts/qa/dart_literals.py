from pathlib import Path
import json,re
# Dart lexical string reader; skips comments, recursively skips interpolation code.
def literals(s):
 n=len(s);out=[]
 def code(i,end=False):
  depth=0
  while i<n:
   if s.startswith('//',i):
    j=s.find('\n',i);i=n if j<0 else j+1;continue
   if s.startswith('/*',i):
    j=s.find('*/',i+2);i=n if j<0 else j+2;continue
   if s[i] in "'\"":i=string(i);continue
   if end:
    if s[i]=='{':depth+=1
    if s[i]=='}':
     if depth==0:return i+1
     depth-=1
   i+=1
  return i
 def string(i):
  raw=i>0 and s[i-1]=='r' and (i<2 or not s[i-2].isalnum());q=s[i]*3 if s.startswith(s[i]*3,i) else s[i];i+=len(q);start=i
  while i<n:
   if s.startswith(q,i):out.append((start,i,s[start:i]));return i+len(q)
   if not raw and s[i]=='\\':i+=2;continue
   if not raw and s.startswith('${',i):out.append((start,i,s[start:i]));i=code(i+2,True);start=i;continue
   i+=1
  return i
 code(0);return out

# --- Batch7 CLI: count hard-coded UI string literals (ratchet) ---
import sys
UI_CALLS=re.compile(r"\b(?:Text|SelectableText|ActionButton|Section|EmptyState|CustomerProblem|BuildToPrimaryButton|SplyzoPrimaryButton)\s*\(\s*(?:text\s*:\s*)?(r?['\"])")
UI_NAMED=re.compile(r"\b(?:label|labelText|hintText|hint|tooltip|semanticsLabel|title|subtitle|message|actionLabel|helperText|helper|errorText|text|caption|heading|buttonText|emptyText|placeholder)\s*:\s*(r?[\'\"])")
ALLOW=re.compile(r"^[\s\d\W_]*$|^[A-Z0-9_]+$|^Splyzo$")
def ui_literal_count(root):
 total=0;hits=[]
 for f in sorted(Path(root).rglob("*.dart")):
  s=f.read_text(errors="ignore")
  # blank comments to avoid counting commented UI
  s=re.sub(r"//[^\n]*","",s)
  for pat in (UI_CALLS,UI_NAMED):
   for m in pat.finditer(s):
    q=m.group(1)[-1];i=m.end();j=s.find(q,i)
    if j<0:continue
    val=s[i:j]
    if ALLOW.match(val.strip()):continue
    total+=1;hits.append(f"{f}:{s[:m.start()].count(chr(10))+1}:{val[:60]}")
 return total,hits
def parse_ceilings(text):
 out={}
 for m in re.finditer(r"dart_literals\.py\s+customer=(\d+)\s+vendor=(\d+)",text):
  out={"customer":int(m.group(1)),"vendor":int(m.group(2))}
 return out
def ratchet_errors(actuals,ceilings,base=None):
 errors=[]
 for app,n in actuals.items():
  c=ceilings.get(app)
  if c is None:errors.append(f"ERROR: no ceiling given for {app}; pass {app}=<count>");continue
  if n>c:errors.append(f"ERROR: {app} has {n} hard-coded UI literals, above ceiling {c}")
  if n<c:errors.append(f"ERROR: {app} ceiling {c} has slack (actual {n}); tighten it to {n} in splyzo-ui-guard.yml")
  if base and app in base and c>base[app]:
   errors.append(f"ERROR: {app} ceiling widened {base[app]}->{c}; ceilings only shrink")
 return errors
if __name__=="__main__":
 if "--self-test" in sys.argv:
  # Ratchet: exact passes; slack, growth, widening, missing all fail.
  assert ratchet_errors({"customer":5,"vendor":7},{"customer":5,"vendor":7},{"customer":9,"vendor":7})==[]
  assert ratchet_errors({"customer":5},{"customer":6})
  assert ratchet_errors({"customer":6},{"customer":5})
  assert ratchet_errors({"customer":5},{"customer":5},{"customer":4})
  assert ratchet_errors({"customer":5},{})
  assert parse_ceilings("python3 scripts/qa/dart_literals.py customer=391 vendor=509")=={"customer":391,"vendor":509}
  print("ratchet self-test ok")
  import tempfile,os
  with tempfile.TemporaryDirectory() as d:
   Path(d,"a.dart").write_text("Text(\n 'Hello user')\nText(\"World\")\nlabel: 'Name'\ntooltip: 'Help'\nText(strings.ok)\nlabel: 'OK_CODE'\nTextSpan(text: 'Span words')\nhint: 'Type here'\n// Text('commented out')\n")
   n,h=ui_literal_count(d);assert n==6,(n,h);print("self-test ok",n)
  sys.exit(0)
 ceilings={};base=None;args=sys.argv[1:]
 if "--base-guard" in args:
  i=args.index("--base-guard");base=parse_ceilings(Path(args[i+1]).read_text(errors="ignore"))
  if not base:
   print("ERROR: --base-guard file has no dart_literals ceilings; widening cannot be checked");sys.exit(1)
  args=args[:i]+args[i+2:]
 for a in args:
  if "=" in a:
   k,v=a.split("=",1);ceilings[k]=int(v)
 actuals={};hits={}
 for app,root in [("customer","apps/customer_app/lib"),("vendor","apps/vendor_app/lib")]:
  n,h=ui_literal_count(root);actuals[app]=n;hits[app]=h
  print(f"{app} hard-coded UI literals: {n} (ceiling {ceilings.get(app)})")
 errors=ratchet_errors(actuals,ceilings,base)
 for e in errors:print(e)
 for app in actuals:
  if ceilings.get(app) is not None and actuals[app]>ceilings[app]:
   print("\n".join(hits[app][:20]))
 sys.exit(1 if errors else 0)

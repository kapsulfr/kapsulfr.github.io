import json,subprocess,html,re,os,sys
SRC=sys.argv[1]
d=json.loads(subprocess.check_output(['node','-e','global.window={};require("%s/cours.js");require("%s/programme.js");require("%s/niveaux.js");require("%s/lecons.js");process.stdout.write(JSON.stringify({C:window.COURS,P:window.P,N:window.NIV||{},ML:window.ML||[]}))'%(SRC,SRC,SRC,SRC)]))
C,P,N,ML=d['C'],d['P'],d['N'],d['ML']
import unicodedata
MLSUB={'ma':'Maths','fr':'Français','hg':'Histoire-géo-EMC','sc':'Sciences','lv':'Langues','ar':'Arts, musique et EPS','tr':'Méthodes'}
def slug(t):
    t=unicodedata.normalize('NFKD',t.lower()).encode('ascii','ignore').decode()
    t=re.sub(r'[^a-z0-9]+','-',t).strip('-')
    w=[x for x in t.split('-') if x not in ('le','la','les','l','de','des','du','d','et','a','au','aux','un','une','en')]
    return '-'.join(w)[:60].strip('-')
MLURL={};_u=set()
for m in ML:
    b='lecon-'+slug(m[3]);u=b;k=2
    while u in _u: u=f'{b}-{k}';k+=1
    _u.add(u);MLURL[m[0]]=u+'.html'
MLBYCH={}
for m in ML: MLBYCH.setdefault(m[4],[]).append(m)
import datetime,hashlib
TODAY=datetime.date.today().isoformat()
NIVL=['Niveau 1 · Facile','Niveau 2 · Moyen','Niveau 3 · Type brevet']
def nb(t):
    t=t.replace('« ','«\u00a0').replace(' »','\u00a0»')
    return re.sub(r' ([?:!;])','\u00a0\\1',t)
SUB={"ma":"Maths","fr":"Français","hi":"Histoire","ge":"Géographie","em":"EMC","pc":"Physique-chimie","sv":"SVT","te":"Technologie","an":"Anglais","es":"Espagnol","al":"Allemand","ap":"Arts plastiques","mu":"Éducation musicale","ep":"EPS","ha":"Histoire des arts","mi":"EMI"}
ORD=list(SUB)
BASE="https://kapsulfr.fr"
def inline(t):
    t=html.escape(t,quote=False)
    t=re.sub(r'\*\*(.+?)\*\*',r'<b>\1</b>',t)
    return re.sub(r'(?<![\w*])\*(?=\S)([^*\n]+?)(?<=\S)\*(?![\w*])',r'<i>\1</i>',t)
def md(t):
    out=[]
    for blk in t.split('\n\n'):
        L=blk.split('\n');items=[l[2:] for l in L if l.startswith('- ')];head=[l for l in L if not l.startswith('- ')]
        if head: out.append('<p>'+'<br>'.join(inline(h) for h in head)+'</p>')
        if items: out.append('<ul>'+''.join('<li>'+inline(i)+'</li>' for i in items)+'</ul>')
    return '\n'.join(out)
def plain(t,n=150):
    t=t.replace('*','').replace('\n',' ');t=re.sub(r'\s+',' ',t).strip()
    if len(t)<=n:return t
    t=t[:n];return t[:t.rfind(' ')]+'…'
CSS="""@font-face{font-family:Manrope;font-weight:500;src:url(/manrope-500.woff2) format("woff2");font-display:swap}@font-face{font-family:Manrope;font-weight:800;src:url(/manrope-800.woff2) format("woff2");font-display:swap}@font-face{font-family:Unbounded;font-weight:800;src:url(/unbounded-800.woff2) format("woff2");font-display:swap}:root{--bg:#f6f3ef;--card:#fff;--ink:#1a1613;--brown:#7a4b2c;--mute:#6f655d;--line:#e4ddd5}@media(prefers-color-scheme:dark){:root{--bg:#141110;--card:#1d1916;--ink:#f3eee9;--brown:#c08a5e;--mute:#a89d93;--line:#332c27}}*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:500 17px/1.65 Manrope,system-ui,sans-serif}a{color:var(--brown)}header{border-bottom:1px solid var(--line)}header .w{display:flex;align-items:center;gap:10px;padding:14px 20px}.logo{display:flex;align-items:center;gap:8px;font:800 20px Unbounded,sans-serif;color:var(--ink);text-decoration:none}.w{max-width:760px;margin:0 auto;padding:20px}h1{font:800 clamp(24px,5vw,34px)/1.2 Unbounded,sans-serif;margin:8px 0 6px}h2{font:800 20px/1.3 Unbounded,sans-serif;margin:34px 0 8px}.tag{font-weight:800;color:var(--brown);text-transform:uppercase;font-size:13px;letter-spacing:.06em}.mute{color:var(--mute)}nav.bc{font-size:14px;color:var(--mute)}nav.bc a{color:var(--mute)}.cta{display:flex;flex-wrap:wrap;gap:10px;align-items:center;background:var(--card);border:1px solid var(--line);border-radius:18px;padding:16px 18px;margin:22px 0}.btn{display:inline-block;background:var(--ink);color:var(--bg);text-decoration:none;font-weight:800;padding:12px 20px;border-radius:999px}ul{padding-left:22px}li{margin:4px 0}.list{list-style:none;padding:0;display:grid;gap:8px}.list a{display:block;background:var(--card);border:1px solid var(--line);border-radius:14px;padding:12px 16px;text-decoration:none;color:var(--ink);font-weight:800}.list a:hover{border-color:var(--brown)}footer{border-top:1px solid var(--line);margin-top:40px;font-size:14px;color:var(--mute)}dl.voc{display:grid;gap:8px;margin:0}dl.voc div{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:10px 14px}dl.voc dt{font-weight:800}dl.voc dd{margin:2px 0 0}.ex{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:14px 18px;margin:12px 0}.ex h3{font:800 15px/1.3 Manrope,sans-serif;color:var(--brown);margin:0 0 6px;text-transform:uppercase;letter-spacing:.04em}details{margin-top:8px;border-top:1px dashed var(--line);padding-top:8px}summary{cursor:pointer;font-weight:800;color:var(--brown)}ol.qz{padding-left:22px}ol.qz li{margin:10px 0}ol.qz ul{list-style:none;padding:0;margin:4px 0;display:flex;flex-wrap:wrap;gap:6px}ol.qz ul li{margin:0;background:var(--card);border:1px solid var(--line);border-radius:999px;padding:2px 12px;font-size:15px}"""
LOGO='<svg viewBox="0 0 32 32" width="28" height="28" aria-hidden="true"><g transform="rotate(-40 16 16)"><path d="M16 9.5H9.5a6.5 6.5 0 0 0 0 13H16z" fill="currentColor"/><path d="M16 9.5h6.5a6.5 6.5 0 0 1 0 13H16z" fill="#7a4b2c"/></g></svg>'
def page(path,title,desc,body,ld=None):
    url=BASE+path
    ldj=('<script type="application/ld+json">'+json.dumps(ld,ensure_ascii=False)+'</script>') if ld else ''
    return f'''<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{html.escape(title)}</title><meta name="description" content="{html.escape(desc)}"><link rel="canonical" href="{url}"><meta property="og:title" content="{html.escape(title)}"><meta property="og:description" content="{html.escape(desc)}"><meta property="og:url" content="{url}"><meta property="og:image" content="{BASE}/thumb.png"><meta property="og:type" content="article"><link rel="icon" href="/favicon.ico" sizes="48x48"><link rel="icon" type="image/svg+xml" href="/favicon.svg?v=2"><style>{CSS}</style>{ldj}</head><body><header><div class="w"><a class="logo" href="/">{LOGO}Kapsul</a></div></header><main class="w">{body}</main><footer><div class="w">Kapsul · site gratuit pour réviser la 3e et le brevet 2027, conforme au programme officiel de 3e. <a href="/cours.html">Tous les cours</a> · <a href="/lecons.html">Mini-leçons</a> · <a href="/">Ouvrir Kapsul</a></div></footer></body></html>'''
out={};urls=[]
by={s:[] for s in ORD}
for c in P: by[c[1]].append(c)
for c in P:
    cid,s,t=c[0],c[1],c[2];secs=C[cid];sub=SUB[s]
    voc=c[4] if len(c)>4 else [];exs=c[5] if len(c)>5 else [];qs=c[7] if len(c)>7 else [];niv=N.get(cid) or []
    title=f"{t} : cours et exercices corrigés 3e ({sub}, brevet 2027) · Kapsul"
    bits=["le cours complet"]+(["3 exercices corrigés du niveau facile au type brevet"] if niv else [])+(["le vocabulaire"] if voc else [])+(["un quiz"] if qs else [])
    desc=plain(f"{t} en 3e ({sub}) : "+", ".join(bits[:-1])+" et "+bits[-1]+". "+secs[0][1],155)
    sib=by[s];i=sib.index(c)
    nav=''.join([f'<a href="/{sib[i-1][0]}.html">← {html.escape(sib[i-1][2])}</a>' if i>0 else '','<span> · </span>' if 0<i<len(sib)-1 else '',f'<a href="/{sib[i+1][0]}.html">{html.escape(sib[i+1][2])} →</a>' if i<len(sib)-1 else ''])
    extra=[]
    if voc: extra.append(("voc","Le vocabulaire à connaître"))
    if niv or exs: extra.append(("exos","Exercices corrigés"))
    if qs: extra.append(("quiz","Quiz : teste-toi"))
    toc='<ul>'+''.join(f'<li><a href="#s{k}">{inline(x[0])}</a></li>' for k,x in enumerate(secs))+''.join(f'<li><a href="#{a}">{b}</a></li>' for a,b in extra)+'</ul>'
    cta=f'<div class="cta"><span>Quiz, exercices et contrôle test sur ce chapitre, avec ta progression :</span><a class="btn" href="/#ch-{cid}">Réviser sur Kapsul</a></div>'
    body=f'<nav class="bc"><a href="/cours.html">Cours de 3e</a> › <a href="/cours.html#{s}">{sub}</a></nav><span class="tag">{sub} · 3e</span><h1>{html.escape(t)}</h1><p class="mute">Le cours, le vocabulaire, des exercices corrigés et un quiz, au programme du brevet 2027.</p>{cta}<h2 style="margin-top:10px">Au sommaire</h2>{toc}'
    body+=''.join(f'<section id="s{k}"><h2>{inline(x[0])}</h2>{md(x[1])}</section>' for k,x in enumerate(secs))
    if voc:
        body+='<section id="voc"><h2>Le vocabulaire à connaître</h2><dl class="voc">'+''.join(f'<div><dt>{inline(a)}</dt><dd>{inline(nb(b))}</dd></div>' for a,b in voc)+'</dl></section>'
    if niv or exs:
        body+='<section id="exos"><h2>Exercices corrigés</h2><p class="mute">Cherche d\'abord seul, puis ouvre l\'indice ou la correction.</p>'
        for j,(q,ind,cor) in enumerate(niv[:3]):
            body+=f'<div class="ex"><h3>{NIVL[j]}</h3>{md(nb(q))}<details><summary>Indice</summary>{md(nb(ind))}</details><details><summary>Correction</summary>{md(nb(cor))}</details></div>'
        dg=lambda x:re.sub(r'\D','',x)
        seen={dg(q[0]) for q in niv}
        k2=0
        for e in exs:
            if len(e)<2 or dg(e[0]) in seen or k2>=4: continue
            k2+=1;j=k2-1
            body+=f'<div class="ex"><h3>Application {j+1}</h3>{md(nb(e[0]))}<details><summary>Correction</summary>{md(nb(e[1]))}</details></div>'
        body+='</section>'
    if qs:
        body+='<section id="quiz"><h2>Quiz : teste-toi</h2><ol class="qz">'
        for j,q in enumerate(qs[:6]):
            qq,o,e=q[0],list(q[1]),(q[2] if len(q)>2 else '')
            r=int(hashlib.md5((cid+qq).encode()).hexdigest(),16)%len(o);oo=o[1:];oo.insert(r,o[0])
            body+=f'<li><b>{inline(nb(qq))}</b><ul>'+''.join(f'<li>{inline(nb(x))}</li>' for x in oo)+f'</ul><details><summary>Réponse</summary><p><b>{inline(nb(o[0]))}</b>'+(f' · {inline(nb(e))}' if e else '')+'</p></details></li>'
        body+='</ol></section>'
    if MLBYCH.get(cid):
        body+='<section id="lecons"><h2>Les mini-leçons de ce chapitre</h2><ul class="list">'+''.join(f'<li><a href="/{MLURL[m[0]]}">{html.escape(m[3])}</a></li>' for m in MLBYCH[cid])+'</ul></section>'
    body+=cta+f'<p>{nav}</p>'
    body+=f'<h2>Les autres cours de {sub} en 3e</h2><ul class="list">'+''.join(f'<li><a href="/{x[0]}.html">{html.escape(x[2])}</a></li>' for x in sib if x[0]!=cid)+'</ul>'
    ld={"@context":"https://schema.org","@graph":[{"@type":"LearningResource","name":t,"description":desc,"educationalLevel":"3e (collège)","learningResourceType":["cours","exercices corrigés","quiz"],"inLanguage":"fr","about":sub,"isAccessibleForFree":True,"url":f"{BASE}/{cid}.html","dateModified":TODAY,"publisher":{"@type":"Organization","name":"Kapsul","url":BASE}},{"@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","position":1,"name":"Cours de 3e","item":f"{BASE}/cours.html"},{"@type":"ListItem","position":2,"name":sub,"item":f"{BASE}/cours.html#{s}"},{"@type":"ListItem","position":3,"name":t,"item":f"{BASE}/{cid}.html"}]}]}
    out[f"{cid}.html"]=page(f"/{cid}.html",title,desc,body,ld);urls.append(f"/{cid}.html")
mlurls=[];PT={c[0]:c[2] for c in P}
for m in ML:
    mid,ms,th,t,ch,bd,ex,pg,qz=m
    sub=MLSUB.get(ms,ms);u=MLURL[mid]
    title=f"{t} : mini-leçon de 3e ({sub}) · Kapsul"
    desc=plain(f"{t} en 3e, en 2 minutes : "+bd,155)
    cta=f'<div class="cta"><span>Fais le quiz de cette mini-leçon et suis ta progression :</span><a class="btn" href="/#ml-{mid}">Réviser sur Kapsul</a></div>'
    body=f'<nav class="bc"><a href="/lecons.html">Mini-leçons</a> › <a href="/lecons.html#{ms}">{html.escape(sub)}</a></nav><span class="tag">{html.escape(sub)} · {html.escape(th)}</span><h1>{html.escape(t)}</h1><p class="mute">L’essentiel en 2 minutes, avec un exemple corrigé, le piège à éviter et un quiz.</p>'
    body+=f'<section id="cours"><h2>Ce qu’il faut retenir</h2>{md(nb(bd))}</section>'
    if ex and len(ex)>1: body+=f'<section id="exemple"><h2>Exemple corrigé</h2><div class="ex">{md(nb(ex[0]))}<details><summary>Correction</summary>{md(nb(ex[1]))}</details></div></section>'
    if pg: body+=f'<section id="piege"><h2>Le piège à éviter</h2>{md(nb(pg))}</section>'
    if qz:
        body+='<section id="quiz"><h2>Quiz : teste-toi</h2><ol class="qz">'
        for q in qz[:5]:
            qq,o,e=q[0],list(q[1]),(q[2] if len(q)>2 else '')
            r=int(hashlib.md5((mid+qq).encode()).hexdigest(),16)%len(o);oo=o[1:];oo.insert(r,o[0])
            body+=f'<li><b>{inline(nb(qq))}</b><ul>'+''.join(f'<li>{inline(nb(x))}</li>' for x in oo)+f'</ul><details><summary>Réponse</summary><p><b>{inline(nb(o[0]))}</b>'+(f' · {inline(nb(e))}' if e else '')+'</p></details></li>'
        body+='</ol></section>'
    body+=cta
    if ch in PT: body+=f'<p>Le cours complet : <a href="/{ch}.html">{html.escape(PT[ch])}</a></p>'
    sib=[x for x in ML if x[1]==ms and x[2]==th and x[0]!=mid]
    if sib: body+=f'<h2>Les autres mini-leçons · {html.escape(th)}</h2><ul class="list">'+''.join(f'<li><a href="/{MLURL[x[0]]}">{html.escape(x[3])}</a></li>' for x in sib)+'</ul>'
    ld={"@context":"https://schema.org","@graph":[{"@type":"LearningResource","name":t,"description":desc,"educationalLevel":"3e (collège)","learningResourceType":["mini-leçon","exemple corrigé","quiz"],"timeRequired":"PT2M","inLanguage":"fr","about":sub,"isAccessibleForFree":True,"url":f"{BASE}/{u}","dateModified":TODAY,"publisher":{"@type":"Organization","name":"Kapsul","url":BASE}},{"@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","position":1,"name":"Mini-leçons","item":f"{BASE}/lecons.html"},{"@type":"ListItem","position":2,"name":sub,"item":f"{BASE}/lecons.html#{ms}"},{"@type":"ListItem","position":3,"name":t,"item":f"{BASE}/{u}"}]}]}
    out[u]=page("/"+u,title,desc,body,ld);mlurls.append("/"+u)
li='<span class="tag">Mini-leçons de 3e</span><h1>'+str(len(ML))+' mini-leçons pour réviser le brevet 2027</h1><p class="mute">Chaque notion en 2 minutes, avec un exemple corrigé, le piège à éviter et un quiz. Gratuit.</p><div class="cta"><span>Fais les quiz et suis ta progression :</span><a class="btn" href="/#lecons">Ouvrir Kapsul</a></div>'
for k,v in MLSUB.items():
    L=[m for m in ML if m[1]==k]
    if not L: continue
    li+=f'<h2 id="{k}">{html.escape(v)}</h2>'
    for th in dict.fromkeys(m[2] for m in L):
        li+=f'<p class="tag" style="margin:16px 0 6px">{html.escape(th)}</p><ul class="list">'+''.join(f'<li><a href="/{MLURL[m[0]]}">{html.escape(m[3])}</a></li>' for m in L if m[2]==th)+'</ul>'
out["lecons.html"]=page("/lecons.html","Mini-leçons de 3e gratuites pour le brevet 2027 · Kapsul","Toutes les notions de 3e en 2 minutes : maths, français, histoire-géo, sciences, langues et méthodes, avec exemple corrigé, piège à éviter et quiz.",li)
idx='<span class="tag">Programme de 3e</span><h1>Tous les cours de 3e pour le brevet 2027</h1><p class="mute">'+str(len(P))+' chapitres dans '+str(len(ORD))+' matières, gratuits. Chaque cours se révise ensuite sur Kapsul avec des quiz, des exercices et des contrôles tests.</p><div class="cta"><span>Réviser avec quiz, fiches et brevets blancs :</span><a class="btn" href="/">Ouvrir Kapsul</a></div>'
for s in ORD:
    if by[s]: idx+=f'<h2 id="{s}">{SUB[s]}</h2><ul class="list">'+''.join(f'<li><a href="/{c[0]}.html">{html.escape(c[2])}</a></li>' for c in by[s])+'</ul>'
out["cours.html"]=page("/cours.html","Cours de 3e gratuits pour le brevet 2027 · Kapsul","Tous les cours de 3e (maths, français, histoire-géo, sciences, langues, arts, EPS, EMI) pour réviser le brevet 2027 gratuitement, chapitre par chapitre.",idx)
sm='<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n  <url><loc>https://kapsulfr.fr/</loc><changefreq>weekly</changefreq><priority>1.0</priority></url>\n  <url><loc>https://kapsulfr.fr/cours.html</loc><changefreq>monthly</changefreq><priority>0.8</priority></url>\n'+''.join(f'  <url><loc>{BASE}{u}</loc><lastmod>'+TODAY+'</lastmod><changefreq>monthly</changefreq><priority>0.6</priority></url>\n' for u in urls)+'  <url><loc>https://kapsulfr.fr/lecons.html</loc><changefreq>monthly</changefreq><priority>0.8</priority></url>\n'+''.join(f'  <url><loc>{BASE}{u}</loc><lastmod>'+TODAY+'</lastmod><changefreq>monthly</changefreq><priority>0.5</priority></url>\n' for u in mlurls)+'</urlset>\n'
out["sitemap.xml"]=sm
for k,v in out.items():
    p=os.path.join(SRC,k);open(p,'w').write(v)
print(len(out),"fichiers")

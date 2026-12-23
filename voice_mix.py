# raw text-to-speech -> shouts (pushed, short room echo) and radio lines (narrow band, crushed, squelch)
import sys,glob,os,numpy as np
from scipy.io import wavfile
from scipy.signal import butter,sosfilt,resample_poly
raw,rad,out=sys.argv[1:4]; os.makedirs(out,exist_ok=True); rng=np.random.default_rng(3); SR=22050
def load(f):
    sr,x=wavfile.read(f); x=x.astype(float)/32768; e=np.convolve(np.abs(x),np.ones(220)/220,'same'); k=np.where(e>.012)[0]
    return x[max(0,k[0]-150):k[-1]+500]
def save(n,x,p=.92): x=x/np.max(np.abs(x))*p; wavfile.write(f'{out}/{n}.wav',SR,(x*32767).astype(np.int16)); return len(x)/SR
def bp(x,a,b,o=2): return sosfilt(butter(o,[a,b],'band',fs=SR,output='sos'),x)
def level(x): e=np.sqrt(np.convolve(x*x,np.ones(900)/900,'same'))+.02; return x/e**.75
L=[]
for f in glob.glob(raw+'/*.wav'):
    x=load(f); x=level(bp(x,180,8500)); x=x/np.max(np.abs(x)); x=x+.8*bp(x,1500,4200); x=np.tanh(2.6*x)
    x=np.concatenate([x,np.zeros(4400)]); y=x.copy()
    for d,g in ((.031,.22),(.067,.15),(.119,.10),(.18,.06)): n=int(d*SR); y[n:]+=g*bp(x,300,3000)[:-n]
    L.append(save(os.path.basename(f)[:-4],y))
R=[]
for f in glob.glob(rad+'/*.wav'):
    x=level(bp(load(f),320,3100,4)); x=x/np.max(np.abs(x)); x=np.tanh(3*x); x=np.round(x*24)/24
    n=len(x); hiss=bp(rng.normal(size=n+3600),500,3400); drop=1-.5*(np.interp(np.arange(n),np.arange(0,n+900,900),rng.random(n//900+2))>.93)
    y=hiss*.022/np.std(hiss)*1.2; y[1500:1500+n]+=x*drop*.8
    sq=bp(rng.normal(size=1300),700,3300)*np.linspace(1,.2,1300); y[:1300]+=sq*.25; y[-1300:]+=sq[::-1]*.3
    R.append(save('radio_'+os.path.basename(f)[:-4],bp(y,280,3300,2),.8))
print(len(L),'shouts',round(min(L),2),'-',round(max(L),2),'s;',len(R),'radio',round(min(R),1),'-',round(max(R),1),'s')

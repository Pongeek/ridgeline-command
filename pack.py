import sys,zipfile,os
d=sys.argv[1]; o=os.path.join(d,'RidgelineCommand.zip')
with zipfile.ZipFile(o,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
    for n in ['RidgelineCommand.exe','HOW TO PLAY.txt']+['config (examples)/'+f for f in sorted(os.listdir(os.path.join(d,'config (examples)')))]: z.write(os.path.join(d,n),'Ridgeline Command/'+n)
z=zipfile.ZipFile(o); print('bad file:',z.testzip(),z.namelist(),round(os.path.getsize(o)/1e6,1),'MB')

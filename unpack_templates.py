import sys,zipfile,shutil,os
z=zipfile.ZipFile(sys.argv[1])
for n in ['version.txt','windows_release_x86_64.exe','windows_debug_x86_64.exe']:
    with z.open('templates/'+n) as a, open(os.path.join(sys.argv[2],n),'wb') as b: shutil.copyfileobj(a,b)

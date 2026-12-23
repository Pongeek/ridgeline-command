import sys
from PIL import Image
d,out,cols,*n=sys.argv[1:]; cols=int(cols); w,h=960,540
s=Image.new('RGB',(w*cols,h*((len(n)+cols-1)//cols)))
for i,x in enumerate(n): s.paste(Image.open(f'{d}/{x}.png').convert('RGB').resize((w,h)),(i%cols*w,i//cols*h))
s.save(f'{d}/{out}.jpg',quality=88)

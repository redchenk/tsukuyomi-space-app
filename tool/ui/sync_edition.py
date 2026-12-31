"""Sync edition artwork and font subsets. Requires fonttools[woff]."""
from pathlib import Path
import sys, re, shutil
from fontTools.ttLib import TTFont

src = Path(sys.argv[1]) / 'src/frontend/assets'
dest = Path('assets/edition')
for group in ['account','commons','entry','portraits','tide','walk','room','drift','writing','download','pixel','design-system','navigation/search','access/shrine','seasons/new-year-2027']:
    folder = dest / group.split('/')[-1]
    folder.mkdir(exist_ok=True, parents=True)
    for asset in sorted((src/group).iterdir()):
        if asset.suffix not in {'.jpg','.webp','.svg','.png','.mp4'}: continue
        if asset.name=='title.svg':
            # Resolve CSS colour scheme at build time, as Flutter uses its own theme.
            title=re.sub('<style>.*?</style>', '', asset.read_text())
            (folder / 'title.svg').write_text(title)
            (folder / 'title-dark.svg').write_text(title.replace('#303030','#f2f6ff'))
        else: shutil.copyfile(asset, folder / asset.name)
shutil.copyfile(src/'icons/google-login.png', dest/'account/google-login.png')
fonts = dest / 'type'
fonts.mkdir(exist_ok=True)
for name in ['outfit','tsuki-sc-1','tsuki-sc-2','tsuki-sc-3']:
    font=TTFont(src/f'type/{name}.woff2', recalcTimestamp=False)
    font.flavor=None
    font.save(fonts/f'{name}.ttf')
shutil.copyfile(src/'type/OFL.txt','assets/site/edition-OFL.txt')

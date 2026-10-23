import re
s = open('listing.md').read()
def sec(name):
    m = re.search(r'## ' + re.escape(name) + r'[^\n]*\n(.*?)(?=\n## |\Z)', s, re.S)
    return m.group(1).strip().split('\n\nAlternates')[0].strip()
for name, limit in [('Name', 30), ('Subtitle', 30), ('Promotional text', 170), ('Keywords', 100), ('Description', 4000)]:
    t = sec(name); print(f"{name:18} {len(t):5} / {limit}  {'OK' if len(t) <= limit else 'TOO LONG'}")
kw = sec('Keywords').split(','); words = set((sec('Name') + ' ' + sec('Subtitle')).lower().replace('&', '').split())
print('keyword repeats of name/subtitle:', [k for k in kw if k in words] or 'none')

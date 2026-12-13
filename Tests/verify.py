from pathlib import Path
import json, subprocess, re, xml.etree.ElementTree as ET
for doc in [Path("README.md"), Path("REQUIREMENTS.md"), *Path("UI").glob("*.md")]:
    for link in re.findall(r"\]\(([^)]+)\)", doc.read_text()):
        if not link.startswith("https://"):
            assert (doc.parent / link.split("#")[0]).exists(), link
ui = Path('UI/index.html').read_text()
for link in re.findall(r'href="([^"]+)"',ui):
    assert ('id="'+link[1:]+'"' in ui) if link.startswith('#') else (Path('UI') / link).is_file()
assert all(path.isascii() for path in re.findall(r'<path[^>]* d="([^"]+)"',ui))
for number in '①②③④':
    assert ui.count(number) >= 2
project = Path('SkyWatch.xcodeproj')
scheme = ET.parse(project/'xcshareddata/xcschemes/SkyWatch.xcscheme')
data = json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(project/'project.pbxproj')]))
obj = data['objects']
app,widget = obj[data['rootObject']]['targets']
assert scheme.find('.//BuildableReference').get('BlueprintIdentifier') == app
assert obj[obj[app]['dependencies'][0]]['target'] == widget
for target,folder in [(app,'App'),(widget,'Widget')]:
    phases = {obj[p]['isa']:obj[p] for p in obj[target]['buildPhases']}
    def inputs(kind):
        return {obj[obj[f]['fileRef']]['path'] for f in phases['PBX'+kind+'BuildPhase']['files']}
    assert inputs('Sources') == {p.name for d in [folder,'Shared'] for p in Path(d).glob('*.swift')}
    assert inputs('Resources') == ({'Mist.png','Assets.xcassets'} if target == app else {'Mist.png'}) and Path('Shared/Mist.png').exists()
    if target == app: assert inputs('CopyFiles') == {'SkyWidget.appex'}
print('✓ UI 链接、流程编号、共享方案、构建源文件、资源及扩展嵌入')

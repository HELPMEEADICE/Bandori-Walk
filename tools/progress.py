"""Create or advance the user-requested, evidence-based task ledger."""
from sources import *
from datetime import datetime,timezone
from argparse import ArgumentParser
import re
brief=(P/'PROJECT_BRIEF.zh-CN.md').read_text(encoding='utf-8')
phases=re.findall(r'Phase (\d+)[：:](.+?)。',brief)
modules=['environment','core','asset','import','world','physics','world','loader','material','shader','shader','camera','render','interaction','lifts','events','light','weather','roof','debug','menu','language','motion','qa','optimization','review','validation','export','smoke','fix','delivery']
criteria=[
'Godot MCP 返回版本，三校路径可读，Vulkan 实机记录，匹配的双端导出模板可用',
'Godot Editor 导入无报错，能够从独立 Git 工程运行主场景',
'三校双版本独立重开并核对哈希、网格、贴图和运行部件',
'逐校提取、构建资源库，重开核对表面数、顶点、索引和空间范围。重跑可复用未改分块',
'花咲川 099 实景可走，室内外真实可见',
'校门默认位姿通过脚底、净空和走入测试',
'羽丘 0.5.1 和月之森 R01.14 实景可走并验证出生点',
'按住任一 Ctrl 选择 1–3，可回本校门，同步释放资源，切换 10 圈',
'每校所有有效材质的节点、依赖、属性可追溯',
'原生贴图、颜色、法线、特殊节点在实机中复核',
'植被风、玻璃及金属按天气、昼夜在真机检查',
'三校每校至少 30 个可比机位、实图、指标及差异分类',
'按同机位复拍、经实机查看并标记余差',
'主要门原轴心和行程，交互遮挡、防夹、反向、通行、跨校',
'羽丘四梯五站，真移动、按钮、搭乘、防夹、切校和暂停',
'开关、窗、抽屉按正确 ID 绑定，实测',
'连续 24 时、太阳和夜间室内外光源联动',
'八天气及参数过渡，雨量风力可控',
'雨滴与地面湿润按遮挡高度图裁剪，室内向外可见',
'Del 面板 11 页、诊断、预设、书签及摄影模式在独立包中可操作',
'Esc、按键重绑、设置持久化及损坏恢复实测',
'四语无漏键或占位符失配，布局及字体实机复核',
'第一人称行走、蹲、跳、跨级、回退、飞行/Noclip 恢复均验证',
'沿校门、楼梯、教室、附楼回程实走，不能用飞行代替',
'分块、复用、逐校驻留、性能与内存曲线实测',
'独立审核报告、修复及实机复拍',
'分辨率、四语、昼夜天气、FPS、内存及延迟统计',
'Windows ZIP 与 Linux tar.zst 可独立解压并核对校验值',
'在可用平台上实际运行独立包，未能验证的部分说明原因',
'对测试失败复盘并回归',
'逐项核对第 28、29 节，不能以完成百分比替代证据']
def now():return datetime.now(timezone.utc).isoformat(timespec='seconds')
def init():
    assert len(phases)==len(criteria)
    return [dict(id='PH-'+i,title=t,module=modules[int(i)],school='all',priority='P0' if int(i) in [0,1,2,3,4,5,6,7,8,9,10,11,12,22,23] else 'P2' if int(i)>=24 else 'P1',dependencies=[] if int(i)==0 else ['PH-%02d'%j for j in {1:[0],2:[0],3:[2],4:[1,3],5:[4],6:[3],7:[6],8:[2],9:[8],10:[9],11:[6,10],13:[5],14:[6],15:[13],16:[9],17:[16],19:[1],20:[1],21:[1],22:[5],23:[6,22],24:[7],25:[11],26:[20,21,24],27:[6,7],28:[27],29:[23,25,26,28]}.get(int(i),[int(i)-1])],status='TODO',files=[],acceptance_criteria=[criteria[int(i)]],test_results=[],screenshot_evidence=[],last_modified=now()) for i,t in phases]
if __name__=='__main__':
    parser=ArgumentParser()
    parser.add_argument('ids',nargs='?',default='')
    parser.add_argument('state',nargs='?',choices=['TODO','IN_PROGRESS','IMPLEMENTED','TESTING','FAILED_QA','VERIFIED','BLOCKED'])
    parser.add_argument('--files',nargs='*',default=[])
    parser.add_argument('--shots',nargs='*',default=[])
    parser.add_argument('--result')
    a=parser.parse_args();fp=P/'TASKS.json'
    data=json.loads(fp.read_text(encoding='utf-8')) if fp.exists() else {'brief':'PROJECT_BRIEF.zh-CN.md','version':'0.1.0','tasks':init()}
    for id in filter(None,a.ids.split(',')):
        t=data['tasks'][int(id)]
        if a.state:t['status']=a.state
        for f in a.files+a.shots:assert (P/f).exists(),f
        t['files']=list(dict.fromkeys(t['files']+a.files))
        t['screenshot_evidence']=list(dict.fromkeys(t['screenshot_evidence']+a.shots))
        if a.result:t['test_results'].append(a.result)
        t['last_modified']=now()
        if t['status']=='VERIFIED':assert t['test_results'] and t['files']
    dump(fp,data)

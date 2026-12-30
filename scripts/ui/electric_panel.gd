extends VBoxContainer

const Ink=preload("res://scripts/ui/ink.gd")
var bank:Node
var skin:Ink
var menus:Array[OptionButton]=[]
var scope:="*"
var info:Label
var meter:=0.
var labels:PackedStringArray
var caption:Label
var campus:String
const ZONES:=["window","middle","aisle","board","main","warm","exit","car"]

func setup(host:Node,style:Ink)->void:
	bank=host.atmosphere.lamps
	skin=style
	campus=bank.school
	var locale:String=host.settings.language
	var words:Dictionary={
		"zh_CN":"当前校园|建筑|楼层|房间|回路|全部|自动|手动保持|强制开启|强制关闭|启动闪动|实时灯|阴影|灯具|开关|靠窗|中间|走廊侧|黑板|主灯|装饰|应急|轿厢|分段",
		"ja":"現在の学校|校舎|階|部屋|回路|すべて|自動|手動保持|強制点灯|強制消灯|始動時の点滅|光源|影|器具|スイッチ|窓側|中央|廊下側|黒板|主照明|装飾|非常灯|かご|区間",
		"en":"Campus|Building|Floor|Room|Circuit|All|Auto|Hold|Force on|Force off|Startup flicker|Lights|Shadows|Fixtures|Switches|Window|Center|Aisle|Board|Main|Accent|Emergency|Cabin|Section",
		"ko":"현재 학교|건물|층|방|회로|전체|자동|수동 유지|강제 켜기|강제 끄기|시동 깜박임|광원|그림자|등기구|스위치|창가|중앙|복도 쪽|칠판|주 조명|장식|비상등|승강기|구간"}
	labels=words.get(locale,words.en).split("|")
	caption=skin.label("",14,Ink.MINT,true)
	add_child(caption)
	for j in 4:
		var row:=skin.hbox(10)
		add_child(row)
		var label:=skin.label(labels[j+1],14)
		label.custom_minimum_size.x=skin.px(85)
		row.add_child(label)
		var menu:=OptionButton.new()
		menu.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		menu.fit_to_longest_item=false
		row.add_child(menu)
		menus.append(menu)
		menu.item_selected.connect(func(_index):_select(j+1))
	var actions:=skin.hbox(4)
	add_child(actions)
	for j in 4:
		var b:=skin.button(labels[6+j],_apply.bind(j),"normal",32,13)
		b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		actions.add_child(b)
	var toggle:=CheckBox.new()
	toggle.text=labels[10]
	toggle.button_pressed=bank.flicker
	toggle.toggled.connect(func(on):bank.flicker=on)
	add_child(toggle)
	info=skin.label("",13,Ink.SOFT,false,true)
	add_child(info)
	_select(0)

func _select(depth:int)->void:
	var path:=[]
	for j in 4:
		var menu:=menus[j]
		if j>=depth:
			menu.clear()
			menu.add_item(labels[5])
			menu.set_item_metadata(0,"")
			var names:=[]
			if j==path.size():
				var parent:="*" if path.is_empty() else "/".join(path)
				for id in bank.scopes.get(parent,[]):
					var code:String=id.split("/")[j]
					if code not in names:names.append(code)
			names.sort()
			for code in names:
				var text:String=code
				if j==3:
					if code in ZONES:text=labels[15+ZONES.find(code)]
					elif code.begins_with("section"):text=labels[23]+" "+code.substr(7)
				menu.add_item(text)
				menu.set_item_metadata(menu.item_count-1,code)
			menu.disabled=names.is_empty()
			menu.select(0)
		if menu.selected>0:path.append(menu.get_item_metadata(menu.selected))
	scope="*" if path.is_empty() else "/".join(path)
	caption.text=labels[0]+"  ·  "+campus.to_upper()+"  /  "+scope
	meter=0.

func _apply(j:int)->void:
	if bank.school!=campus:return
	bank.control(scope,j)
	meter=0.

func _process(dt:float)->void:
	meter-=dt
	if meter>0. or not is_visible_in_tree() or bank.school!=campus:return
	meter=.25
	var count:=0
	var kelvin:=0.
	var gain:=0.
	var buttons:=[]
	for id in bank.scopes.get(scope,[]):
		var c:Dictionary=bank.channels[id]
		count+=c.members.size()
		for rec in c.members:
			kelvin+=rec.kelvin
			gain+=rec.gain
		for key in bank.bindings.get(id,[]):
			if key not in buttons:buttons.append(key)
	info.text="%s %d/%d    %s %d/%d    %s %d    %.0f%%    %.0f K\n%s %d   %s"%[labels[11],bank.active_count,bank.LEVELS[bank._quality],labels[12],bank.shadow_count,[1,3,5][bank._quality],labels[13],count,100.*gain/maxi(count,1),kelvin/maxi(count,1),labels[14],buttons.size()," · ".join(buttons.slice(0,3))]

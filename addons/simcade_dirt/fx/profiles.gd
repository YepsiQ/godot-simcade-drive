extends RefCounted
# Profile defaults and panel metadata share one definition.
const GROUPS := ["Lastik","Motor","Toprak","Su","Işık"]
const TITLES := ["Lastik dumanı","Motor ve buhar","Toprak tozu","Su spreyi","Ortak render"]
const ROWS := [
	[["smoke","Yoğunluk",1.0,0,2,"Tekerlekten çıkan duman miktarı."],
	["size","Başlangıç boyutu",1.0,0.35,2,"Lastiğe yakın ilk bulutun büyüklüğü."],
	["life","Ömür",3.6,0.6,8,"Dumanın havada kaldığı süre, saniye."],
	["grow","Genişleme",1.0,0.1,2,"İzin arkada ne kadar yayılacağı."],
	["curl","Türbülans",1.0,0,2,"Dumanın kıvrılma ve dağılma gücü."],
	["heat","Sıcaklık etkisi",1.0,0,1.5,"Isınan lastiklerin duman artışı. Tutuş değişmez."],
	["rubber","Duman rengi",Color("c4ccd1"),0,0,"Lastikten çıkan dumanın ana rengi."]],
	[["engine","Yoğunluk",1.0,0,2,"Kaput çevresindeki duman miktarı."],
	["exhaust","Duman rengi",Color("88919c"),0,0,"Motor dumanı tonu. Yağ bu rengi koyulaştırır."],
	["rise","Yükselme hızı",1.0,0.2,2,"Duran araçta yükselme hızı."],
	["wake","Hava akımı",1.0,0,2,"Hızlandıkça dumanın arkaya yatması."],
	["steam","Buhar yayılımı",1.0,0.2,2,"Buharın sıcak havada açılma ve yükselme hızı."]],
	[["dust","Yoğunluk",1.0,0,2,"Havaya kalkan ince toprak miktarı."],
	["earth","Zemin rengi",Color("aa8761"),0,0,"İnce tozun zeminle paylaştığı ton."],
	["moist","Toprak nemi",0.0,0,1,"Kuru tozdan ağır, ıslak sıçramalara geçiş."],
	["grain","Parçacık boyutu",1.0,0.35,2,"İlk toz bulutunun genişliği."],
	["settle","Çökme",1.0,0,2,"Toprağın yere geri inme hızı."],
	["hang","Havada kalma",5.2,1,8,"İnce tozun havada kalacağı saniye."]],
	[["water","Yoğunluk",1.0,0,2,"Su sisi ve damla miktarı."],
	["drop","Boyut",1.0,0.35,2,"Tekerlek arkasındaki sisin boyutu."],
	["spread","Dağılım",1.0,0.1,2,"Su izinin iki yana açılması."],
	["speed","Hız etkisi",1.0,0.1,2,"Düşük hızda spreyin ne kadar erken başladığı."]],
	[["light","Işık kontrastı",1.0,0,1.6,"Bulutun aydınlık ve gölgeli yüzlerini ayırır."],
	["phase","Saçılım",0.36,0,0.76,"Işığa doğru bakarken görünen pus."],
	["fade","Yumuşak geçiş",0.38,0.05,1.4,"Zemin ve gövde kenarına yaklaşırken solma."],
	["wind","Yanal rüzgâr",0.48,-5,5,"Saniyede metre. Eksi değer yönü çevirir."],
	["cross","Boyuna rüzgâr",0.18,-5,5,"Parkur boyunca esen rüzgâr."],
	["budget","Parçacık bütçesi",1.0,0.15,1,"Yeni bulutlar için kullanılabilecek pay."]]
]
const PATH := "user://particle_00.cfg"
var values := {}

func _init() -> void:
	var saved := ConfigFile.new()
	var loaded := FileAccess.file_exists("res://addons/simcade_dirt/fx/particle_defaults.cfg") and saved.load("res://addons/simcade_dirt/fx/particle_defaults.cfg")==OK
	for page in ROWS:
		for row in page:
			var x = saved.get_value("pilot",row[0],row[2]) if loaded else row[2]
			if typeof(x)!=typeof(row[2]):
				x = row[2]
			values[row[0]] = x if x is Color else clampf(x,row[3],row[4])

func save() -> bool:
	var cfg := ConfigFile.new()
	for key in values:
		cfg.set_value("pilot",key,values[key])
	return cfg.save(PATH)==OK

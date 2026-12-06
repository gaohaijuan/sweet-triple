# Candy Beach names into data/i18n/<lang>.json (appended; other entries untouched).
import json, sys, os
REPO = sys.argv[1]
L = ["en", "ja", "ko", "es_419", "pt_BR", "fr", "de", "it", "id", "vi", "ru", "tr", "th", "ar", "hi"]
def row(s): return dict(zip(L, [x.strip() for x in s.split("|")]))
ROOM = row("Candy Beach | キャンディビーチ | 캔디 비치 | Playa de Dulces | Praia Doce | Plage Bonbon | Bonbon-Strand | Spiaggia Caramella | Pantai Permen | Bãi Biển Kẹo | Конфетный пляж | Şeker Plajı | ชายหาดลูกกวาด | شاطئ الحلوى | कैंडी बीच")
SLOT = {
 "沙滩地面": row("Sand | 砂浜 | 모래사장 | Arena | Areia | Sable | Sand | Sabbia | Pasir | Bãi cát | Песок | Kum | พื้นทราย | الرمال | रेत"),
 "遮阳伞": row("Parasol | パラソル | 파라솔 | Sombrilla | Guarda-sol | Parasol | Sonnenschirm | Ombrellone | Payung Pantai | Dù che nắng | Зонтик | Şemsiye | ร่มชายหาด | مظلة | छाता"),
 "躺椅": row("Lounger | デッキチェア | 선베드 | Camastro | Espreguiçadeira | Transat | Liegestuhl | Lettino | Kursi Santai | Ghế nằm | Шезлонг | Şezlong | เก้าอี้อาบแดด | كرسي استرخاء | आराम कुर्सी"),
 "游泳圈": row("Swim Ring | 浮き輪 | 튜브 | Flotador | Boia | Bouée | Schwimmring | Salvagente | Ban Renang | Phao bơi | Круг | Simit | ห่วงยาง | عوامة | स्विम रिंग"),
 "冲浪板架": row("Surfboards | サーフボード | 서핑보드 | Tablas de surf | Pranchas de surfe | Planches de surf | Surfbretter | Tavole da surf | Papan Selancar | Ván lướt sóng | Доски для серфинга | Sörf Tahtaları | กระดานโต้คลื่น | ألواح التزلج | सर्फ़बोर्ड"),
 "冰沙小摊": row("Slush Stand | かき氷屋台 | 슬러시 가게 | Puesto de granizados | Barraca de raspadinha | Stand à granités | Slush-Stand | Chiosco granite | Kios Es Serut | Quầy đá bào | Ларёк с напитками | İçecek Standı | ร้านน้ำแข็งปั่น | كشك المثلجات | स्लश स्टॉल"),
 "沙堡": row("Sandcastle | 砂のお城 | 모래성 | Castillo de arena | Castelo de areia | Château de sable | Sandburg | Castello di sabbia | Istana Pasir | Lâu đài cát | Замок из песка | Kumdan Kale | ปราสาททราย | قلعة رملية | रेत का महल"),
 "小游艇": row("Little Yacht | ヨット | 요트 | Yate | Iate | Petit yacht | Kleine Jacht | Yacht | Kapal Pesiar | Du thuyền | Яхта | Yat | เรือยอชต์ | يخت صغير | छोटी नौका"),
 "栈桥": row("Pier | 桟橋 | 부두 | Muelle | Píer | Ponton | Steg | Pontile | Dermaga | Cầu tàu | Пирс | İskele | สะพานท่าเรือ | رصيف | घाट"),
 "灯塔": row("Lighthouse | 灯台 | 등대 | Faro | Farol | Phare | Leuchtturm | Faro | Mercusuar | Hải đăng | Маяк | Deniz Feneri | ประภาคาร | منارة | लाइटहाउस"),
}
NOUN = {
 "sand": row("Sand | 砂浜 | 모래사장 | Arena | Areia | Sable | Sand | Sabbia | Pasir | Cát | Песок | Kum | ทราย | رمال | रेत"),
 "parasol": row("Parasol | パラソル | 파라솔 | Sombrilla | Guarda-sol | Parasol | Sonnenschirm | Ombrellone | Payung | Dù | Зонтик | Şemsiye | ร่ม | مظلة | छाता"),
 "lounger": row("Lounger | デッキチェア | 선베드 | Camastro | Espreguiçadeira | Transat | Liegestuhl | Lettino | Kursi Santai | Ghế nằm | Шезлонг | Şezlong | เก้าอี้อาบแดด | كرسي استرخاء | आराम कुर्सी"),
 "ring": row("Swim Ring | 浮き輪 | 튜브 | Flotador | Boia | Bouée | Schwimmring | Salvagente | Ban Renang | Phao bơi | Круг | Simit | ห่วงยาง | عوامة | स्विम रिंग"),
 "surf": row("Surfboards | サーフボード | 서핑보드 | Tablas | Pranchas | Planches | Surfbretter | Tavole | Papan Selancar | Ván lướt sóng | Доски | Sörf Tahtaları | กระดานโต้คลื่น | ألواح تزلج | सर्फ़बोर्ड"),
 "kiosk": row("Stand | 屋台 | 가게 | Puesto | Barraca | Stand | Stand | Chiosco | Kios | Quầy | Ларёк | Standı | ร้าน | كشك | स्टॉल"),
 "castle": row("Sandcastle | 砂のお城 | 모래성 | Castillo | Castelo | Château | Sandburg | Castello | Istana Pasir | Lâu đài cát | Замок | Kumdan Kale | ปราสาททราย | قلعة | रेत का महल"),
 "yacht": row("Yacht | ヨット | 요트 | Yate | Iate | Yacht | Jacht | Yacht | Kapal Pesiar | Du thuyền | Яхта | Yat | เรือยอชต์ | يخت | नौका"),
 "pier": row("Pier | 桟橋 | 부두 | Muelle | Píer | Ponton | Steg | Pontile | Dermaga | Cầu tàu | Пирс | İskele | สะพานท่าเรือ | رصيف | घाट"),
 "lighthouse": row("Lighthouse | 灯台 | 등대 | Faro | Farol | Phare | Leuchtturm | Faro | Mercusuar | Hải đăng | Маяк | Deniz Feneri | ประภาคาร | منارة | लाइटहाउस"),
}
STYLE = {
 "草莓奶油": row("Strawberry Cream | いちごクリーム | 딸기 크림 | de fresa y crema | de morango com creme | fraise-crème | Erdbeersahne | fragola e panna | Krim Stroberi | kem dâu | Клубника со сливками | Çilekli Krema | สตรอว์เบอร์รีครีม | فراولة بالكريمة | स्ट्रॉबेरी क्रीम"),
 "柠檬糖霜": row("Lemon Sugar | レモンシュガー | 레몬 슈가 | de limón azucarado | de limão açucarado | citron sucré | Zitronenzucker | limone zuccherato | Gula Lemon | chanh đường | Лимонная глазурь | Şekerli Limon | เลมอนน้ำตาล | ليمون بالسكر | लेमन शुगर"),
 "莓果马卡龙": row("Berry Macaron | ベリーマカロン | 베리 마카롱 | de macarón de frutos rojos | de macaron de frutas vermelhas | macaron aux baies | Beeren-Macaron | macaron ai frutti di bosco | Makaron Beri | macaron dâu rừng | Ягодный макарон | Böğürtlenli Makaron | มาการองเบอร์รี | ماكرون التوت | बेरी मैकरॉन"),
 "草莓威化": row("Strawberry Wafer | いちごウエハース | 딸기 웨이퍼 | de oblea de fresa | de wafer de morango | gaufrette fraise | Erdbeerwaffel | wafer alla fragola | Wafer Stroberi | bánh xốp dâu | Клубничная вафля | Çilekli Gofret | เวเฟอร์สตรอว์เบอร์รี | ويفر الفراولة | स्ट्रॉबेरी वेफ़र"),
 "巧克力饼干": row("Choc Cookie | チョコクッキー | 초코 쿠키 | de galleta de chocolate | de biscoito de chocolate | cookie chocolat | Schokokeks | biscotto al cioccolato | Kue Cokelat | bánh quy sô-cô-la | Шоколадное печенье | Çikolatalı Kurabiye | คุกกี้ช็อกโกแลต | كوكيز الشوكولاتة | चॉको कुकी"),
 "棉花糖": row("Marshmallow | マシュマロ | 마시멜로 | de malvavisco | de marshmallow | guimauve | Marshmallow | marshmallow | Marshmallow | kẹo dẻo | Маршмеллоу | Marshmallow | มาร์ชเมลโล | مارشميلو | मार्शमैलो"),
 "柠檬片": row("Lemon Slice | レモンスライス | 레몬 조각 | de rodaja de limón | de rodela de limão | rondelle de citron | Zitronenscheibe | fetta di limone | Irisan Lemon | lát chanh | Долька лимона | Limon Dilimli | เลมอนสไลซ์ | شريحة ليمون | लेमन स्लाइस"),
 "薄荷甜甜圈": row("Mint Donut | ミントドーナツ | 민트 도넛 | de dona de menta | de donut de menta | donut menthe | Minz-Donut | ciambella alla menta | Donat Mint | bánh vòng bạc hà | Мятный пончик | Naneli Donut | โดนัทมินต์ | دونات النعناع | मिंट डोनट"),
 "草莓柠檬": row("Strawberry Lemon | いちごレモン | 딸기 레몬 | de fresa y limón | de morango e limão | fraise-citron | Erdbeer-Zitrone | fragola e limone | Stroberi Lemon | dâu chanh | Клубника и лимон | Çilek ve Limon | สตรอว์เบอร์รีเลมอน | فراولة وليمون | स्ट्रॉबेरी लेमन"),
 "薄荷巧克力": row("Mint Choc | チョコミント | 민트 초코 | de menta y chocolate | de menta com chocolate | menthe-chocolat | Minz-Schoko | menta e cioccolato | Mint Cokelat | bạc hà sô-cô-la | Мятный шоколад | Naneli Çikolata | มินต์ช็อก | نعناع بالشوكولاتة | मिंट चॉको"),
 "蜜桃雪葩": row("Peach Sorbet | ピーチシャーベット | 복숭아 셔벗 | de sorbete de durazno | de sorbet de pêssego | sorbet pêche | Pfirsichsorbet | sorbetto alla pesca | Sorbet Persik | sorbet đào | Персиковый сорбет | Şeftalili Sorbe | ซอร์เบต์พีช | سوربيه الخوخ | पीच सॉर्बे"),
 "柠檬汽水": row("Lemonade | レモネード | 레모네이드 | de limonada | de limonada | limonade | Limonade | limonata | Limun | nước chanh | Лимонад | Limonata | น้ำมะนาว | ليموناضة | नींबू पानी"),
 "西瓜": row("Watermelon | スイカ | 수박 | de sandía | de melancia | pastèque | Wassermelone | anguria | Semangka | dưa hấu | Арбуз | Karpuz | แตงโม | بطيخ | तरबूज़"),
 "草莓蛋糕": row("Strawberry Cake | いちごケーキ | 딸기 케이크 | de pastel de fresa | de bolo de morango | gâteau fraise | Erdbeerkuchen | torta alla fragola | Kue Stroberi | bánh dâu | Клубничный торт | Çilekli Pasta | เค้กสตรอว์เบอร์รี | كعكة الفراولة | स्ट्रॉबेरी केक"),
 "薄荷蛋白霜": row("Mint Meringue | ミントメレンゲ | 민트 머랭 | de merengue de menta | de merengue de menta | meringue menthe | Minz-Baiser | meringa alla menta | Meringue Mint | meringue bạc hà | Мятное безе | Naneli Beze | เมอแรงก์มินต์ | مرينغ النعناع | मिंट मेरिंग"),
 "柠檬蛋白霜": row("Lemon Meringue | レモンメレンゲ | 레몬 머랭 | de merengue de limón | de merengue de limão | meringue citron | Zitronen-Baiser | meringa al limone | Meringue Lemon | meringue chanh | Лимонное безе | Limonlu Beze | เมอแรงก์เลมอน | مرينغ الليمون | लेमन मेरिंग"),
 "莓果圣代": row("Berry Sundae | ベリーサンデー | 베리 선데 | de sundae de frutos rojos | de sundae de frutas vermelhas | sundae aux baies | Beeren-Eisbecher | coppa ai frutti di bosco | Sundae Beri | kem ly dâu rừng | Ягодный сандей | Böğürtlenli Sundae | ซันเดย์เบอร์รี | آيس كريم التوت | बेरी संडे"),
 "威化饼干": row("Wafer | ウエハース | 웨이퍼 | de oblea | de wafer | gaufrette | Waffel | wafer | Wafer | bánh xốp | Вафля | Gofret | เวเฟอร์ | ويفر | वेफ़र"),
 "巧克力排块": row("Chocolate Bar | 板チョコ | 판초콜릿 | de tableta de chocolate | de barra de chocolate | tablette chocolat | Schokoladentafel | tavoletta di cioccolato | Batang Cokelat | thanh sô-cô-la | Плитка шоколада | Çikolata Tableti | ช็อกโกแลตแท่ง | لوح الشوكولاتة | चॉकलेट बार"),
 "柠檬酥饼": row("Lemon Shortbread | レモンショートブレッド | 레몬 쇼트브레드 | de galleta de limón | de amanteigado de limão | sablé citron | Zitronenkeks | frollino al limone | Kue Lemon | bánh bơ chanh | Лимонное печенье | Limonlu Kurabiye | ชอร์ตเบรดเลมอน | بسكويت الليمون | लेमन शॉर्टब्रेड"),
 "草莓旋纹": row("Strawberry Swirl | いちごスワール | 딸기 소용돌이 | de remolino de fresa | de espiral de morango | spirale fraise | Erdbeerwirbel | spirale alla fragola | Pusaran Stroberi | xoáy dâu | Клубничный вихрь | Çilek Girdaplı | สตรอว์เบอร์รีสวิร์ล | دوامة الفراولة | स्ट्रॉबेरी स्वर्ल"),
 "柠檬糖": row("Lemon Drop | レモンキャンディ | 레몬 캔디 | de caramelo de limón | de bala de limão | bonbon citron | Zitronenbonbon | caramella al limone | Permen Lemon | kẹo chanh | Лимонный леденец | Limon Şekerli | ลูกอมเลมอน | حلوى الليمون | लेमन ड्रॉप"),
 "草莓糖粒": row("Strawberry Sprinkle | いちごスプリンクル | 딸기 스프링클 | de chispitas de fresa | de granulado de morango | vermicelles fraise | Erdbeerstreusel | codette alla fragola | Taburan Stroberi | cốm dâu | Клубничная посыпка | Çilekli Süslemeli | โรยสตรอว์เบอร์รี | رشات الفراولة | स्ट्रॉबेरी स्प्रिंकल"),
 "汽水波纹": row("Soda Ripple | ソーダウェーブ | 소다 물결 | de ondas de soda | de ondas de refrigerante | vagues soda | Limowellen | onde di soda | Riak Soda | gợn sóng soda | Газированные волны | Soda Dalgalı | คลื่นโซดา | تموجات الصودا | सोडा लहर"),
 "心心星星": row("Hearts & Stars | ハートと星 | 하트 별 | de corazones y estrellas | de corações e estrelas | cœurs et étoiles | Herzen & Sterne | cuori e stelle | Hati & Bintang | tim và sao | Сердечки и звёзды | Kalp ve Yıldızlı | หัวใจและดวงดาว | قلوب ونجوم | दिल और तारे"),
}
PAT = {"en": "{s} {n}", "ja": "{s}の{n}", "ko": "{s} {n}", "es_419": "{n} {s}", "pt_BR": "{n} {s}", "fr": "{n} {s}",
       "de": "{n} „{s}“", "it": "{n} {s}", "id": "{n} {s}", "vi": "{n} {s}", "ru": "{n} «{s}»", "tr": "{s} {n}",
       "th": "{n}{s}", "ar": "{n} {s}", "hi": "{s} {n}"}
# item (Chinese name) -> (slot noun, style)
house = json.load(open(REPO + "/data/house.json", encoding="utf-8"))
beach = [r for r in house["rooms"] if r["id"] == "beach"][0]
SLOTKEY = {"sand": "sand", "parasol": "parasol", "lounger": "lounger", "ring": "ring", "surf": "surf", "kiosk": "kiosk",
           "castle": "castle", "yacht": "yacht", "pier": "pier", "lighthouse": "lighthouse"}
STYLE_OF = {}
for s in beach["slots"]:
    for it in s["items"]:
        nm = it["name"]
        st = next(k for k in sorted(STYLE, key=len, reverse=True) if nm.startswith(k))
        STYLE_OF[nm] = (s["id"], st)
TW = str.maketrans({"滩": "灘", "纹": "紋", "阳": "陽", "伞": "傘", "柠": "檸", "马": "馬", "龙": "龍", "饼": "餅", "干": "乾",
                    "冲": "衝", "摊": "攤", "圣": "聖", "栈": "棧", "块": "塊", "灯": "燈"})
def zh_tw(t): return t.replace("小游艇", "小遊艇").translate(TW)
entries = {"糖果海滩": {**ROOM}}
for k, v in SLOT.items(): entries[k] = dict(v)
for nm, (sid, st) in STYLE_OF.items():
    entries[nm] = {l: PAT[l].format(s=STYLE[st][l], n=NOUN[SLOTKEY[sid]][l]) for l in L}
# English: kiosk/sand wording polish
for nm in entries:
    if nm.endswith("冰沙摊") or nm.endswith("汽水摊"): pass
for lang in L + ["zh", "zh_TW"]:
    p = f"{REPO}/data/i18n/{lang}.json"; txt = open(p, encoding="utf-8").read(); t = json.loads(txt)
    for k, v in entries.items():
        t[k] = k if lang == "zh" else zh_tw(k) if lang == "zh_TW" else v[lang]
    open(p, "w", encoding="utf-8").write(json.dumps(t, ensure_ascii=False, indent=2) + ("\n" if txt.endswith("\n") else ""))
print(len(entries))
for k in ["草莓奶油遮阳伞", "柠檬汽水摊", "心心星星沙滩", "小游艇", "莓果圣代小游艇"]:
    print(k, entries[k]["en"], "|", entries[k]["de"], "|", entries[k]["ja"], "|", zh_tw(k))

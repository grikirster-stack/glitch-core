//! Слова, которых в детском чате быть не должно (scripts/core/chat_filter.gd). Всё в нижнем регистре, «ё»
//! записана как «е». После корня через чёрточку — куски обычных слов, в которых он не страшен: «страхуй»,
//! «скипидар». Меняются вместе с игрой на Godot: сверка `chat` пробует каждое слово.

/// Буквы и во что они читаются: знак под знаком.
pub(super) type Swaps = (&'static str, &'static str);

/// Русское слово целиком.
pub(super) const RU_WORDS: &str = "\
    бля мля пздц пиздц епт епта ебт ебта еб ебу еби хули хуле хую похую нахую нах пох хер хера \
    херу хером хере нахер похер нихера дохера сука суки суку сукой суке сучка сучки сучку сучкой \
    сучара сцуко сцука соси отсоси манда манду манды мандой минет минета минету сиси сисек сися \
    лох лохи лоха лохов лоху лохом чмо даун дауны дауна даунов дауну тупой тупая тупые тупое \
    дура дуры дуре дуру дурой дурень дурачок дурачки заткнись заткнитесь сдохни сдохните убейся \
    урод урода уроду уродом уроде уроды уродов уродам уродами уродах уродец уродка уродки жид \
    жиды жида жидам жидом хач хачи хача хачей хачик хохол хохлы хохла хохлов хохлу хохлом хохлам \
    хохлушка русня педик педики педика педиков";

/// Корень где угодно в слове.
pub(super) const RU_ROOTS: &str = "\
    хуй-страху-психу-штриху-плоху хуя-страху-психу-штриху-плоху хуе-страху-психу-штриху-плоху \
    хуи пизд пизж пезд писд бляд блиад блиат уеб-луеб-куеб-руеб заеб наеб выеб проеб доеб поеб \
    ъеб ьеб долбоеб долбаеб далбаеб мудак мудил мудоз мудач пидор пидар-скипидар-лапидар пидр \
    педри гандон гондон залуп шлюх шлух шалав дроч-гидроч говн-еговн-иговн-саговн-баговн \
    гавн-агавн дерьм жоп письк писюн сиськ титьк вагин сексуал изнасил педофил проститу мастурб \
    онанис дебил идиот придур кретин-секретин дегенерат имбецил тупиц-ступиц тупорыл ублюд \
    мраз-мразв сволоч скотин чмошн лошар жиртрест уродин кацап москал жидов нигер-нигери-нигерск \
    черномаз узкоглаз";

/// Начало слова.
pub(super) const RU_HEADS: &str = "\
    блят бляд порн секс-секст трахн трахат трахал трахаю трахае пенис-пенист уродск твар гнид \
    падл стерв-стервят чурк перд дурак мандавош херн херов херач сучар чмыр";

/// Начало слова после приставок, их бывает до двух: «за-ебал», «об-о-срал».
pub(super) const RU_STEMS: &str = "\
    ебат ебал ебан ебну ебуч ебаш ебет ебут ебис ебля ебли ебло ебла ебар ебыр ебищ ебен ебов \
    срат срал срак сран срач ссат ссыт ссал ссык ссан-ниссан";

pub(super) const PREFIXES: &str = "\
    недо пере подъ разъ долбо под отъ объ изъ про раз рас при за на вы по до от съ об вз из ис \
    не ни у с о";

/// Личное: мессенджеры, соцсети, почта, пароль, адрес, фамилия.
pub(super) const RU_PRIVATE_WORDS: &str = "вк тг тгк дс инста инсту инсте инстой вкшка";

pub(super) const RU_PRIVATE_HEADS: &str = "\
    телеграм вацап ватсап вотсап уотсап вайбер вибер дискорд инстаграм тикток снапчат снэпчат \
    скайп вконтакт фамили парол адрес имейл емейл емайл эмейл мейл";

/// То же латиницей.
pub(super) const EN_WORDS: &str = "\
    ass arse dick dicks cock cocks sex sexy rape cum tits boobs stfu kys fck fuk fcuk moron \
    stupid penis porno jopa jopu jope";

pub(super) const EN_ROOTS: &str = "\
    fuck shit bitch cunt-scunthorpe asshole ashole bastard whore slut nigg niga faggot fagot \
    retard vagina dildo motherf dumbass dumbas jackass jackas";

pub(super) const EN_HEADS: &str = "porn piss boob";

pub(super) const EN_PRIVATE_WORDS: &str = "vk tg ds insta email mail";

pub(super) const EN_PRIVATE_ROOTS: &str = "\
    telegram whatsap watsap vatsap discord instagram tiktok snapchat skype viber gmail";

/// Обычные английские слова, которые по-русски читаются как грубые: «her» — «хер».
pub(super) const EN_SAFE: &str = "\
    her hers here hera nah hue hues hued lox dura job jobs seek seeks secs paddle paddles \
    paddling padlock padlocks gown gowns eyeball eyeballs pooh pox ebb pueblo waging wagging \
    salvaging scooting hernia";

/// Слова подряд. «фот*» — слово с таким началом, «#» — число цифрами или словом, «$» — дальше слов нет.
pub(super) const PRIVATE_PHRASES: &str = "\
    сколько тебе лет / тебе сколько лет / сколько лет / где ты жив* / где жив* / ты откуда $ / \
    откуда ты $ / из какого города / в каком городе / какой у тебя город / твой номер / мой \
    номер / дай номер / скинь номер / номер тел* / какая школа / в какой школе / номер школы / \
    скинь фот* / пришли фот* / отправь фот* / кинь фот* / покажи фот* / не говори маме / не \
    говори папе / не говори родител* / не рассказывай маме / не рассказывай папе / не \
    рассказывай родител* / точка ру / точка ком / тчк ру / dot com / dot ru / тик ток / в \
    контакте / how old / where do you live / мне # лет / мне # год* / мне уже # / в # классе / \
    на почту / моя почта / твоя почта";

pub(super) const RUDE_PHRASES: &str = "убей себя / убью тебя / kill yourself";

/// Числа словами.
pub(super) const NUMBERS: &str = "\
    ноль нуль один одна два две три четыре пять шесть семь восемь девять zero one two three four \
    five six seven eight nine";

/// Чем кончаются адреса сайтов.
pub(super) const SITES: &str = "\
    ru com net org рф su me io gg tv cc ly app xyz info online site by ua kz pro top club link \
    fun store shop dev";

/// Латинская буква, похожая на русскую: «cyka», «xуй».
pub(super) const LOOKS: Swaps = ("abcehkmoptxyu", "авсенкмортхуи");

/// Латинская буква по звуку: «suka», «blyat».
pub(super) const SOUNDS: Swaps = ("abcdefghijklmnopqrstuvwxz", "абкдефгхийклмнопкрстуввхз");

pub(super) const SOUND_PAIRS: &str = "\
    shch-щ sch-щ sh-ш ch-ч zh-ж kh-х ts-ц ya-я ja-я yu-ю ju-ю yo-е jo-е ye-е je-е";

/// Цифра и значок вместо буквы.
pub(super) const RU_DIGITS: Swaps = ("01346$!", "оизчбси");

pub(super) const EN_DIGITS: Swaps = ("0134578$!", "oieastbsi");

/// Буквы соседних алфавитов.
pub(super) const NEIGHBOURS: Swaps = ("єіїўґ", "еииуг");

/// Латиница с надстрочными знаками: «fück» читается как «fuck».
pub(super) const ACCENTS: Swaps = (
    "ÀÁÂÃÄÅàáâãäåÇçÈÉÊËèéêëÌÍÎÏìíîïÑñÒÓÔÕÖòóôõöÙÚÛÜùúûüÝýÿĞğİıŞş",
    "aaaaaaaaaaaacceeeeeeeeiiiiiiiinnoooooooooouuuuuuuuyyyggiiss",
);

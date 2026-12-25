//  FoodWords.swift — does a recipe contain a food someone must not eat? People type "olas", "piens",
//  "glutēns" or "sieriņš"; recipes say "olu dzeltenumi", "parmezāns", "kuskuss". A SAFETY filter:
//  when in doubt a group blocks. Checked against every library recipe in FoodWordsTests.
//
//  All patterns run on folded text (lowercase, no diacritics): "kviešu" → "kviesu".
//  `asks`  what people type as an allergy          `never` what they type under "Neēd nekad" (only words
//  that name a whole family: "zivis" yes; "piens" there means the drink, not every cheese)
//  `hits`  how recipes name it                      `safe`  look-alikes, removed from the text first

import Foundation

enum FoodWords {
    struct Group {
        let key: String
        let asks: NSRegularExpression
        let never: NSRegularExpression?
        let hits: NSRegularExpression
        let safe: NSRegularExpression?

        init(_ key: String, asks: String, never: String?, hits: String, safe: String? = nil) {
            self.key = key
            self.asks = FoodWords.regex(asks)
            self.never = never.map(FoodWords.regex)
            self.hits = FoodWords.regex(hits)
            self.safe = safe.map(FoodWords.regex)
        }
    }

    // The patterns are constants, compiled by the tests: a typo cannot reach a phone.
    fileprivate static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    static let groups: [Group] = [
        Group("dairy",
              asks: #"\bpien(s|a|u|am|i|in\w*)?\b(?! ?skab)|laktoz|kazein|sukal|sviest(s|u|a|in\w*)?\b|krejum|\bdairy|\bmilk"#,
              never: #"\bpiena (produkt|izstrad)|laktoz"#,
              hits: #"\w*pien(s|a|u|am|i|ins|ina|inu)\b|\bpienpulver\w*|krejum\w*|sviest(s|a|u|am|ins|ina|inu)\b|\w*sier(?!abol)\w*|\bjogurt\w*|\bkefir\w*|\bpanin(as|u|am)\b|\brjazenk\w*|\bbiezpien\w*|\bsukal\w*|kazein|laktoz|\bmo[cz]+arel\w*|\bparme[zs]\w*|\bparmi[gd]\w*|\bfet(a|as|u|ai)\b|\brikot\w*|\bricott?\w*|\bmas[kc]arpon\w*|\bcedar\w*|\bcheddar\w*|\bgo?ud(a|as|u)\b|\bgaud(a|as|u)\b|\bedam(as|a|er)\b|\bemm?ental\w*|\bgru?[iy]j?er\w*|\bgrijer\w*|\bbr[iy][nd]+z\w*|\bbri\b|\bhall?o?u?mi\b|\bgorgonzol\w*|\bro(k|qu)efor\w*|\b[kc]amamber\w*|\bcamembert\w*|\bprovolon\w*|\bpe[kc]orino?\w*|\bromano sier\w*|\bqueso\b|\bcolby\b|\bmonterey\b|\btilzit\w*|\bka[yij]mak\w*|\bgh?i\b|\bghee\b|\bfraiche\b|\bkremfres\w*|\bfromage\b|\bkvark\w*|\bcream\b|\bcreme\b|\bleche\b|\bsaldejum\w*|\bburrat\w*|\bpan(ir|eer)\w*|\blabne\w*|\bbesamel\w*|\bbesamel\w*|\bkaramel\w* (merc|konfek|kreml?)\w*|\bdzadzik\w*|\bcacik\w*|\btzatzik\w*|\bsveices\b|\balfredo\b|\bcizburger\w*|\bkondensetais\b|\bvelveet\w*|\bsokolad(e|es|u|em)\b|\birisi?\b|\bkartupelu biezen\w*|\b(kartain|smilsu)\w* mikl\w*|\bnaan\b|\bpesto\b|\bskaba iecirt\w*"#,
              safe: #"\b(kokosriekst\w*|kokos\w*|mandel\w*|soj\w*|auz\w*|ris\w*|\w*riekst\w*|kesju|augu|vegan\w*)( \w+)? (pien|krejum|jogurt|sier|sviest|kefir|saldejum|biezpien)\w*|\bkokosr?i?e?k?s?t?u?pien\w*|\bkokos(pien|krejum|kremej)\w*|\bkakao( vai \w+)? sviest\w*|\bsviesta (kirb|pup|salat)\w*|\bsviest(kirb|pup)\w*|\bkokos\w* cream\b|(?<!balta un )\b(tums|meln|rugt)\w* sokolad\w*|\bcream of tartar\b|\bcreme de\b|\bvegan\w* \w+"#),
        Group("cheese",
              asks: #"\bsier(s|i|a|u|in\w*)\b|\bcheese"#,
              never: #"\bsier(s|i|a|u|in\w*)\b"#,
              hits: #"\w*sier(?!abol)\w*|\bmo[cz]+arel\w*|\bparme[zs]\w*|\bparmi[gd]\w*|\bfet(a|as|u|ai)\b|\brikot\w*|\bricott?\w*|\bmas[kc]arpon\w*|\bcedar\w*|\bcheddar\w*|\bgo?ud(a|as|u)\b|\bgaud(a|as|u)\b|\bedam(as|a|er)\b|\bemm?ental\w*|\bgru?[iy]j?er\w*|\bgrijer\w*|\bbr[iy][nd]+z\w*|\bbri\b|\bhalloumi\b|\bhalumi\b|\bgorgonzol\w*|\brokfor\w*|\bkamamber\w*|\bcamembert\w*|\bprovolon\w*|\bpe[kc]orino?\w*|\bromano sier\w*|\bqueso\b|\bcolby\b|\bmonterey\b|\btilzit\w*|\bburrat\w*|\bpan(ir|eer)\w*|\bcizburger\w*"#,
              safe: #"\bvegan\w* sier\w*"#),
        Group("egg",
              asks: #"\bol(a|as|u|am|in\w*)\b|\bolbaltum\w* \(?ol|\begg"#,
              never: nil,
              hits: #"\bol(a|as|u|am|in\w*)\b|\bolbaltum\w*|\bbaltum(s|i|u)\b|\bdzeltenum\w*|\bmajonez\w*|\ba[ij]oli\b|\bbeze(s)?\b|\bmereng\w*|\bmarengo\b(?! vist)|\bomlet\w*|\bkulten\w*|\bfrit(t)?at\w*|\bsaksuk\w*|\bkarbonar\w*|\bhola?ndie?s\w* merc\w*|\bhollandaise\b|\bbearn\w*|\btartara merc\w*|\bcezar\w* merc\w*|\bbrios\w*|\bbiskvit(s|a|i|u|us)\b|\btort?el?lin\w*|\bravioli\b|\bremulad\w*|\bquiche\b|\beggnog\b|\bsaldejum\w*|\bsvaig\w* (tagliatel|past|fettuc|papar|pappar|lazan)\w*|\bdamu pirkst\w*|\bsavoiardi\b"#,
              safe: #"\bvegan\w* majonez\w*|\bmajonez\w* bez ol\w*|\bpien\w* olbaltum\w*|\bsoj\w* olbaltum\w*"#),
        Group("wheat",
              asks: #"\bkvies|\bmilt(i|u|us|iem)\b|\w*maiz(e|es|i|u|it\w*)\b|\bmakaron|\bpasta\b|\bwheat"#,
              never: nil,
              hits: #"\bkvies\w*|\bmilt(i|u|us|iem|os)\b|maiz(e|es|i|u|em|it\w*|is\w*|ei)\b|\blavas\w*|\bbulcin\w*|\bbrios\w*|\bbaget\w*|\bbaton\w*|\bnaan\b|\bcabat\w*|\bpit(a|as|u)\b|\btortilj\w*|\bgrauzdin\w*|\w*grauzdini\w*|\bpanko\b|\bkruton\w*|\bkreker\w*|\bcepum(s|i|a|u|us|in\w*)\b|\bbiskvit(s|a|i|u|us)\b|\bkuk(a|as|u|in\w*|it\w*)\b|\bkeks\w*|\bpirag\w*|\bpiradzin\w*|\bvafel\w*|\w*makaron(s|i|us|os)\b|\bpast(a|as|u)\b|\bspag\w*|\bspageti\b|\blazan\w*|\bfet(t)?uc\w*|\bpenne\b|\bfusil\w*|\brotini\b|\blingu\w*|\blingvin\w*|\btaljatel\w*|\btagliatel\w*|\bpapardel\w*|\bpappardel\w*|\borzo\b|\bfarfal\w*|\brigaton\w*|\bvermi[sc]el\w*|\btort?el?lin\w*|\bravioli\b|\bnjok\w*|\bgnocch\w*|\bkuskus\w*|\bbulgur\w*|\bmann(a|as|u)\b|\bspelt\w*|\bseitan\w*|\bkamut\w*|\bfarro\b|\bfrike\w*|\bfilo\b|\bmikl(a|as|u)\b|\bgjoz\w*|\b[wv]onton\w*|\bnudel\w*|\budon\w*|\bramen\w*|\bplacen\w*|\bpankuk\w*|\bpelmen\w*|\bvarenik\w*|\bhinkal\w*|\bpic(a|as|u)\b|\bburger\w*|\bsendvic\w*|\bgraham\w*|\bdigestive\b|\bsavoiardi\b|\bpirkstin\w*|\bsojas merc\w*|\bterijaki\b|\bteriyaki\b|\bhoisin\w*|\bkecap\b|\bmaisijum\w* (kuk|pankuk)\w*|\bkus-?kus\w*|\bklij\w*|\bgluten\w*"#,
              safe: #"\bkuku sabzi\b|\bpanna cepums\b|\bbaklazanu pasta\b|\b(kukuruz\w*|kasav\w*|siera|manioku) (\w+ )?(placenis\w*|maizit\w*)|\bkasav\w* maiz\w*|\bkuk(as|u) (par|ap)\w*|\bkeksinu form\w*|\bcepumu pamatn\w*|\bmaizisu iez\w*|\bmiltu suspens\w*|\bmiklas iez\w*|\bpapriku pasta\b|[^,;()]*\bbez ?gluten\w*[^,;()]*|\b(risu|lipigo risu|griku|kukuruz\w*|baltas kukuruzas|mandel\w*|kokos\w*|kartupel\w*|aunazirn\w*|\w*zirnu|tapiok\w*|kasav\w*|maniok\w*|soj\w*|lecu|prosas|sorgo|teff|kvinoj\w*|amarant\w*|linsekl\w*|\w*riekst\w*|pup\w*|banan\w*|harina|topinambur\w*)( \w+)? milt\w*|\b(risu|stikla|konjak\w*|kelp\w*|kukuruz\w*|cukini|aunazirn\w*|pupin\w*) (nudel|makaron|spageti|cepum|kreker)\w*|\bkukuruz\w* (tortilj|maiz|plakanmaiz)\w*|\bmaizes?koks?\w*|\bmaizeskok\w*|\b(tomat\w*|kariju|karija|miso|cili|sezama|tamarind\w*|vanil\w*|garnel\w*|kiploku|ingvera|garsviel\w*|ancov\w*|anco|pup\w*|riekst\w*|mandel\w*|tandoori|masalas?|piparu|paprikas|soj\w*|datel\w*|harisas|kurkumas|zivju|balta miso|fermentet\w* \w+|enciladas?) past(a|as|u|ai)\b"#),
        Group("gluten",
              asks: #"glut|lipekl|celiak|\bgraudaug|\blabib"#,
              never: #"glut|lipekl|celiak"#,
              hits: #"\bkvies\w*|\bmilt(i|u|us|iem|os)\b|maiz(e|es|i|u|em|it\w*|is\w*|ei)\b|\blavas\w*|\bbulcin\w*|\bbrios\w*|\bbaget\w*|\bbaton\w*|\bnaan\b|\bcabat\w*|\bpit(a|as|u)\b|\btortilj\w*|\bgrauzdin\w*|\w*grauzdini\w*|\bpanko\b|\bkruton\w*|\bkreker\w*|\bcepum(s|i|a|u|us|in\w*)\b|\bbiskvit(s|a|i|u|us)\b|\bkuk(a|as|u|in\w*|it\w*)\b|\bkeks\w*|\bpirag\w*|\bpiradzin\w*|\bvafel\w*|\w*makaron(s|i|us|os)\b|\bpast(a|as|u)\b|\bspag\w*|\bspageti\b|\blazan\w*|\bfet(t)?uc\w*|\bpenne\b|\bfusil\w*|\brotini\b|\blingu\w*|\blingvin\w*|\btaljatel\w*|\btagliatel\w*|\bpapardel\w*|\bpappardel\w*|\borzo\b|\bfarfal\w*|\brigaton\w*|\bvermi[sc]el\w*|\btort?el?lin\w*|\bravioli\b|\bnjok\w*|\bgnocch\w*|\bkuskus\w*|\bbulgur\w*|\bmann(a|as|u)\b|\bspelt\w*|\bseitan\w*|\bkamut\w*|\bfarro\b|\bfrike\w*|\bfilo\b|\bmikl(a|as|u)\b|\bgjoz\w*|\b[wv]onton\w*|\bnudel\w*|\budon\w*|\bramen\w*|\bplacen\w*|\bpankuk\w*|\bpelmen\w*|\bvarenik\w*|\bhinkal\w*|\bpic(a|as|u)\b|\bburger\w*|\bsendvic\w*|\bgraham\w*|\bdigestive\b|\bsavoiardi\b|\bpirkstin\w*|\bsojas merc\w*|\bterijaki\b|\bteriyaki\b|\bhoisin\w*|\bkecap\b|\bmaisijum\w* (kuk|pankuk)\w*|\bkus-?kus\w*|\bklij\w*|\bgluten\w*|\bmiez\w*|\bgrub(as|u|am)\b|\bputraim\w*|\biesal\w*|\bal(us|u|um)\b|\bstouts?\b|\bkvas\w*|\brudz\w*|\brupjmaiz\w*|\bauz\w*|\bmusli\b|\bgranol\w*|\bvorcester\w*|\bv[ou]ster\w*"#,
              safe: #"\bkuku sabzi\b|\bpanna cepums\b|\bbaklazanu pasta\b|\b(kukuruz\w*|kasav\w*|siera|manioku) (\w+ )?(placenis\w*|maizit\w*)|\bkasav\w* maiz\w*|\bkuk(as|u) (par|ap)\w*|\bkeksinu form\w*|\bcepumu pamatn\w*|\bmaizisu iez\w*|\bmiltu suspens\w*|\bmiklas iez\w*|\bpapriku pasta\b|[^,;()]*\bbez ?gluten\w*[^,;()]*|\b(risu|lipigo risu|griku|kukuruz\w*|baltas kukuruzas|mandel\w*|kokos\w*|kartupel\w*|aunazirn\w*|\w*zirnu|tapiok\w*|kasav\w*|maniok\w*|soj\w*|lecu|prosas|sorgo|teff|kvinoj\w*|amarant\w*|linsekl\w*|\w*riekst\w*|pup\w*|banan\w*|harina|topinambur\w*)( \w+)? milt\w*|\b(risu|stikla|konjak\w*|kelp\w*|kukuruz\w*|cukini|aunazirn\w*|pupin\w*) (nudel|makaron|spageti|cepum|kreker)\w*|\bkukuruz\w* (tortilj|maiz|plakanmaiz)\w*|\bmaizes?koks?\w*|\bmaizeskok\w*|\b(tomat\w*|kariju|karija|miso|cili|sezama|tamarind\w*|vanil\w*|garnel\w*|kiploku|ingvera|garsviel\w*|ancov\w*|anco|pup\w*|riekst\w*|mandel\w*|tandoori|masalas?|piparu|paprikas|soj\w*|datel\w*|harisas|kurkumas|zivju|balta miso|fermentet\w* \w+|enciladas?) past(a|as|u|ai)\b|\b(griku|kukuruz\w*|risu|prosas|kvinojas) (putraim|parsl|graud)\w*"#),
        Group("barley",
              asks: #"\bmiez|\bgrub(as|u)"#,
              never: nil,
              hits: #"\bmiez\w*|\bgrub(as|u|am)\b|\bputraim\w*|\biesal\w*|\bal(us|u|um)\b|\bstouts?\b|\bkvas\w*"#,
              safe: #"\b(griku|kukuruz\w*|risu|prosas|auzu|kviesu|mannas) putraim\w*"#),
        Group("rye",
              asks: #"\brudz|\brupjmaiz"#,
              never: nil,
              hits: #"\brudz\w*|\brupjmaiz\w*|\bkvas\w*"#),
        Group("oats",
              asks: #"\bauz(as|u|a|in\w*)\b"#,
              never: nil,
              hits: #"\bauz\w*|\bmusli\b|\bgranol\w*"#),
        Group("peanut",
              asks: #"zemesriekst|zemesriex|arahi|peanut"#,
              never: #"zemesriekst|arahi"#,
              hits: #"\bzemesriekst\w*|\barahi\w*|\bsat(ay|e|eja)\b|\bpeanut\w*"#),
        Group("nuts",
              asks: #"(?<!lazdu |indijas |priezu |priedes |ciedru |grieku |brazilijas )\briekst|kokriekst|koku riekst|\bnuts?\b"#,
              never: #"^\W*(visi |jebkadi )?riekst(i|s|u|us|in\w*)\W*$"#,
              hits: #"\w*riekst\w*|\bkokospien\w*|\bkastan\w*|\bmandel\w*|\bpistacij\w*|\bkesju\b|\bkes[jy]?u\w*|\bpekan\w*|\bmakadam\w*|\bmarcip\w*|\bnugat\w*|\bpralin\w*|\bpesto\b|\bnutell?\w*|\bfran[gdz]+ip\w*|\bbakl?ava\w*|\bbaghlav\w*|\bbaghlaw\w*|\bamaret\w*|\barahi\w*|\bsat(ay|e|eja)\b|\bpinjol\w*|\bmusli\b|\bgranol\w*|\bdukk?a\w*|\bromesk\w*|\bamarett?\w*"#,
              safe: #"\bmuskatriekst\w*|\budens(riekst|kastan)\w*"#),
        Group("almond",
              asks: #"\bmandel"#,
              never: nil,
              hits: #"\bmandel\w*|\bmarcip\w*|\bfran[gdz]+ip\w*|\bamaret\w*"#),
        Group("hazelnut",
              asks: #"\blazd"#,
              never: #"\blazd"#,
              hits: #"\blazd\w*|\bnutell?\w*|\bnugat\w*|\bpralin\w*"#),
        Group("walnut",
              asks: #"valriekst|grieku riekst|pekan"#,
              never: nil,
              hits: #"\bvalriekst\w*|\bgrieku riekst\w*|\bpekan\w*"#),
        Group("cashew",
              asks: #"\bkes(j|r|u)|pistac|indijas riekst"#,
              never: nil,
              hits: #"\bkesj?u\w*|\bkesriekst\w*|\bindijas riekst\w*|\bpistac\w*|\bpesto\b"#),
        Group("pinenut",
              asks: #"(priezu|priedes|priedju|ciedru) (riekst|sekl|ciek)"#,
              never: nil,
              hits: #"\b(priezu|priedes|ciedru) (riekst|sekl)\w*|\bpesto\b|\bpinjol\w*"#),
        Group("fish",
              asks: #"\bziv(s|is|ju|i|im|tin\w*)\b|\bfish"#,
              never: #"\bziv(s|is|ju|i|tin\w*)\b(?! merc)"#,
              hits: #"\bziv\w*|\blas(is|a|i|im|u|iem|sa)\b|\btun[cz]\w*|\bmenc\w*|\bhek(s|a|u|i)\b|\bsilk(e|es|u|em|it\w*)\b|\bskumbrij\w*|\bmakrel\w*|\bforel\w*|\bsardin\w*|\ban[cs]ov\w*|\banchov\w*|\bpiks(a|as|u)\b|\bplekst\w*|\bbut(e|es)\b|\basar(is|i)\b|\blidak\w*|\bzandart\w*|\bkarp(a|as|u)\b|\breng(e|es|u)\b|\bbretlin\w*|\bsprot(e|es|u|em)\b|\bzut(is|i)\b|\bpaltus\w*|\bbarramund\w*|\bsnaper\w*|\bstore\b|\bikr(i|u|us|iem)\b|\bkaviar\w*|\bdas(h)?i\b|\bbonito\b|\btilapij\w*|\bcodfish\b|\bvor[cs]ester\w*|\bv[ou]ster\w*|\bnam pla\b|\bsurimi\b|\bcezar\w* merc\w*|\bcezara salat\w*|\bkimci\b|\bputanesk\w*|\bputtanesc\w*|\bdorado\b|\bdorad\w*|\bjurasmel\w*|\bsamsu?\b|\bsalmon\b|\bjuras vel[ts]\w*"#,
              safe: #"\bvegan\w* \w+|\bauster(es|u)? sen\w*"#),
        Group("crustacean",
              asks: #"garnel|\bvez(i|u|is|veid\w*)\b|\bkrab|\bomar|\blangust|\bkrevet|juras velt|crustac|shellfish|shrimp"#,
              never: #"juras velt|vezveid"#,
              hits: #"\w*garnel\w*|\bkrab(i|is|ju|j\w*)\b|\bomar\w*|\bvez(i|u|is|us)\b|\blangust\w*|\bkrevet\w*|\bkril(s|a)\b|\bscampi\b|\bjuras vel[ts]\w*|\bshrimp\w*|\bsurimi\b"#),
        Group("mollusc",
              asks: #"\bgliem|\bmidij|\bauster(es|u|e)?\b|\bkalmar|\bastonk|juras velt|mol[iu]us[kc]|shellfish"#,
              never: #"juras velt|\bgliem(ji|ju)"#,
              hits: #"\w*gliem\w*|\bmidij\w*|\bauster(es|u|em|e)?\b|\bkalmar\w*|\bastonka\w*|\bsepij\w*|\bvongole\b|\bclam\w*|\bjuras vel[ts]\w*|\bkaracis\b"#,
              safe: #"\bauster(es|u) sen\w*"#),
        Group("soy",
              asks: #"\bsoj|\bsoy|\btofu"#,
              never: nil,
              hits: #"\bsoj(a|as|u|am)\b|\btofu\b|\btempeh?\b|\bmiso\b|\bedamam\w*|\btamari\b|\bter[iy]+[jy]?aki\b|\bhoisin\w*|\bkecap\b|\bauster\w* merc\w*|\bponzu\b|\bnatto\b|\bgocudzan\w*|\bgochujang\b"#),
        Group("sesame",
              asks: #"\bsezam|\bsesam|\btahin"#,
              never: nil,
              hits: #"\bsezam\w*|\bsesam\w*|\btahin\w*|\bhumm?us\w*|\bhalv(a|as|u)\b|\bza.?atar\w*|\bzatar\w*|\bshichimi\b|\bbaba ganu\w*|\bbaba ganoush\b|\bhoisin\w*"#),
        Group("celery",
              asks: #"\bseleri|\bceler"#,
              never: nil,
              hits: #"\bseler\w*|\bbuljona? (kubi|pulver|koncentr)\w*|\bdarzenu buljon\w*"#),
        Group("mustard",
              asks: #"\bsinep|\bmustard"#,
              never: nil,
              hits: #"\bsinep\w*|\bdizon\w*|\bmajonez\w*|\bkarija pulver\w*"#),
        Group("sulphite",
              asks: #"sulfit|sera diok|\be220"#,
              never: nil,
              hits: #"\b(balt|sark\w*|sarkan|port|dzirkst\w*|pavar|karst|roza)?vin(s|a|u)\b|\bsidr\w*|\bal(us|u|um)\b|\bser(ijs|ija)\b|\bheres\w*|\bportvin\w*|\brozin\w*|\bsultan\w*|\bbalzam\w*|\bvinet\w*|\b(kaltet|zavet)\w* (aprikoz|plum|aug|ogu|ab|tomat)\w*"#),
        Group("lupin",
              asks: #"\blupin"#,
              never: nil,
              hits: #"\blupin\w*"#),
        Group("legume",
              asks: #"paksaug|(?<!sojas )\bpup(as|u|inas|inu)\b|\bzirni|\blecas"#,
              never: #"paksaug"#,
              hits: #"\bpup(as|a|u|in\w*)\b|\blec(as|a|u|am)\b|\b(\w*un|cukur)?zirn(i|is|u|is\w*)\b|\bsoj\w*|\bfalafel\w*|\bhumm?us\w*|\btofu\b|\bdal\b|\bzemesriekst\w*|\bedamam\w*|\blupin\w*"#,
              safe: #"\b(kafijas|vanilas|kakao) pup\w*"#),
        Group("mushroom",
              asks: #"\bsen(e|es|u|it\w*)\b"#,
              never: #"\bsen(e|es|u|it\w*)\b"#,
              hits: #"\w*sen(e|es|u|em|it\w*)\b|\bsampin\w*|\bgailen\w*|\bbekas?\b|\bbaravik\w*|\bportobello\b|\bsh?i+tak[ei]\b"#),
        Group("pork",
              asks: #"\bcuk(as|u|a|gal\w*)\b|\bpork"#,
              never: #"\bcuk(as|u|a|gal\w*)\b"#,
              hits: #"\bcuk(a|as|u|gal\w*)\b|\bbekon\w*|\bspek(is|a|i|u)\b|\bskink(is|a|i|u|it\w*)\b|\bpancett?\w*|\bprosc?iut\w*|\bsalami\w*|\bcorizo?\w*|\bchorizo\w*|\bdes(a|as|u|in\w*)\b|\basinsdes\w*|\bkielbas\w*|\bkarbonad\w*|\bcisin\w*|\bsardel\w*|\bsalsiccia\b|\bmorsilj\w*"#,
              safe: #"\b(vistas?|liellop\w*|titar\w*|vegan\w*|vegetar\w*|jera)( [^,;]*)? ?\(?(des|skink|bekon|cisin|karbonad)\w*"#),
        Group("sausage",
              asks: #"\bdes(a|as|u|in\w*)\b|\bcisin|\bsardel"#,
              never: #"\bdes(a|as|u|in\w*)\b|\bcisin|\bsardel"#,
              hits: #"\b(asins)?des(a|as|u|in\w*)\b|\bkielbas\w*|\bc?h?orizo\w*|\bsalami\w*|\bsalsiccia\b|\bmorsilj\w*|\bcisin\w*|\bsardel\w*"#),
        Group("meat",
              asks: #"^\W*gal(a|as|u)\W*$"#,
              never: #"^\W*gal(a|as|u)\W*$"#,
              hits: #"\b(cuk|vist|liellop)?gal(a|as|u)\b|\bvist\w*|\bcal(is|a|u|i)\b|\bcuk(a|as|u)\b|\bliellop\w*|\bvers(a|u)\b|\bjer(a|u|s)\b|\bait(as|a|u)\b|\bkaz(as|a) gal\w*|\bpil(e|es|u)\b|\btitar\w*|\btel(a|u)\b|\bspek\w*|\bbekon\w*|\bskink(is|a|i|u|it\w*)\b|\bpancett?\w*|\bprosc?iut\w*|\bsalami\w*|\bc?h?orizo\w*|\b(asins)?des(a|as|u|in\w*)\b|\bkielbas\w*|\bkarbonad\w*|\bcisin\w*|\bkotlet\w*|\bfrikadel\w*|\baknas?\b|\bsalsiccia\b|\bmorsilj\w*"#,
              safe: #"\bvegan\w* \w+"#),
        Group("citrus",
              asks: #"\bcitrus"#,
              never: #"\bcitrus"#,
              hits: #"\bcitron(?!zal|mel)\w*|\bapelsin\w*|\blaim(a|s|u|i|iem|am)\b|\bmandarin\w*|\bgreipfrut\w*|\bkalamans\w*|\bkumkvat\w*|\bcitrus\w*"#),
        Group("tomato",
              asks: #"\btomat"#,
              never: nil,
              hits: #"\w*tomat\w*|\b[kc]e[tc]?[cs]up\w*|\bpass?at(a|as|u)\b|\bsalsa\b|\bmarinar\w*"#),
        Group("cocoa",
              asks: #"\bsokolad|\bkakao"#,
              never: #"\bsokolad"#,
              hits: #"\w*sokolad\w*|\bkakao\b|\bnutell?\w*|\bbrauni\w*"#),
        Group("corn",
              asks: #"\bkukuruz|\bcorn"#,
              never: nil,
              hits: #"\w*kukuruz\w*|\bpolent\w*|\bpopkorn\w*|\bharina\b|\bmasarepa\b|\barep\w*|\bnaco\w*|\btaco\w*"#),
        Group("alcohol",
              asks: #"\balkohol|\bvin(s|a|u|am)\b"#,
              never: #"\balkohol|\bvin(s|a|u|am)\b"#,
              hits: #"\b(balt|sark\w*|port|dzirkst\w*|pavar|karst|roza)?vin(s|a|u)\b|\bal(us|u|um)\b|\bstouts?\b|\bser(ijs|ija)\b|\bheres\w*|\brum(s|a|u)\b|\bbrendij\w*|\bkonjak(s|a|u)\b|\bsake\b|\bmirin\w*|\bdegvin\w*|\bliker\w*|\bvisk(ijs|ija)\b|\bmarsal\w*|\bdzin(s|a|u)\b|\bsidr(s|u)\b"#,
              safe: #"\bvina etik\w*|\w*vina etik\w*|\bvinog\w*|\bkonjaka? nudel\w*"#),
        Group("berries",
              asks: #"^\W*og(as|u|am)\W*$"#,
              never: #"^\W*og(as|u|am)\W*$"#,
              hits: #"\bog(as|u|am)\b|\bzemen\w*|\baven\w*|\bmellen\w*|\bupen\w*|\bjanog\w*|\bkazen\w*|\bdzerven\w*|\bbruklen\w*|\berkskog\w*|\bzilen\w*"#),
    ]
    static let byKey = Dictionary(uniqueKeysWithValues: groups.map { ($0.key, $0) })

    /// For words outside the groups: phrases that only look like the food, unless the typed word names them.
    static let lookalikes: [(word: String, pattern: NSRegularExpression)] = [
        ("kokos", regex(#"\bkokos\w*( \w+)? (pien|krejum|sviest)\w*|\bkokospien\w*"#)),
        ("mandel", regex(#"\bmandel\w* (pien|sviest|milt)\w*"#)),
        ("soj", regex(#"\bsoj\w* (pien|sier)\w*"#)),
        ("auz", regex(#"\bauz\w* pien\w*"#)),
        ("ris", regex(#"\bris\w* (pien|milt|nudel|etik)\w*"#)),
        ("riekst", regex(#"\w*riekst\w* sviest\w*"#)),
        ("kakao", regex(#"\bkakao sviest\w*"#)),
        ("kirb", regex(#"\bsviesta kirb\w*"#)),
        ("pup", regex(#"\bsviesta pup\w*"#)),
        ("muskat", regex(#"\bmuskatriekst\w*"#)),
        ("piparmetr", regex(#"\bpiparmetr\w*"#)),
        ("piparkuk", regex(#"\bpiparkuk\w*"#)),
        ("cukurz", regex(#"\bcukurzirn\w*"#)),
        ("citronz", regex(#"\bcitronzal\w*"#)),
        ("maizesk", regex(#"\bmaizeskok\w*"#)),
        ("tomat", regex(#"\bkirsu tomat\w*"#)),
        ("granat", regex(#"\bgranatabol\w*"#)),
        ("kartup", regex(#"\bzemes abol\w*"#)),
    ]
    /// "vistas fileja bez ādas", "olīvas bez kauliņiem": what is left out is not in the dish.
    private static let without = regex(#"\bbez [a-z]+( un [a-z]+)*"#)
    private static let filler = regex(#"\b(alergij\w*|nepanes\w*|jutig\w*|pret|uz|bez|visi|visas|visa|veida|jebkad\w*|nekad\w*)\b"#)

    /// One typed tag may name several foods: "piens, olas un rieksti".
    enum Rule {
        case group(Group)
        case words(typed: String, [NSRegularExpression])
    }

    static func rules(_ tag: String, never: Bool = false) -> [Rule] {
        var out: [Rule] = []
        let raw = tag.precomposedStringWithCanonicalMapping.lowercased()
        let parts = raw.replacingOccurrences(of: #"\s(un|vai|and|or)\s"#, with: ",", options: .regularExpression)
            .split(whereSeparator: { ",;/+&\n()".contains($0) })
        for part in parts {
            let typed = strip(filler, String(part).folded).trimmed
            guard !typed.isEmpty else { continue }
            let hit = groups.filter { g in (never ? g.never : g.asks).map { found($0, typed) } ?? false }
            if !hit.isEmpty { out += hit.map { .group($0) }; continue }
            let words = part.split(whereSeparator: { !$0.isLetter }).map(String.init)
                .filter { $0.count >= 3 && !found(filler, $0.folded) }.map(wordForms)
            if !words.isEmpty { out.append(.words(typed: typed, words)) }
        }
        return out
    }

    /// Latvian case endings, folded, longest first.
    private static let endings = ["iem", "am", "em", "im", "um", "as", "es", "is", "us", "os", "ju", "a", "e", "i", "u", "s", "o"]
    private static let ending = "(?:" + endings.joined(separator: "|") + ")?"

    /// Every form of one word: cases, "-iņš / -ītis" both ways, "biete → biešu", "briedis → brieža".
    private static func wordForms(_ word: String) -> NSRegularExpression {
        let folded = word.folded
        let end = endings.first { folded.hasSuffix($0) && folded.count - $0.count >= 2 } ?? ""
        var stem = String(folded.dropLast(end.count))
        let bare = String(word.dropLast(end.count))
        for small in ["iņ", "īt", "īš"] where bare.hasSuffix(small) && bare.count - 2 >= 3 { stem = String(bare.dropLast(2)).folded }
        var root = stem
        if stem.count >= 4, let last = stem.last, last == "t" || last == "d" { root = "\(stem.dropLast())(?:\(last)|\(last == "t" ? "s" : "z"))" }
        var p = "\\b\(root)\(stem.count >= 4 ? "(?:t?in|it|is)?" : "")\(ending)\\b"
        if stem.count >= 5 { p += "|\(root)" } else if stem.count == 4 { p += "|\(root)\(ending)\\b" }   // "zemesrieksti", "aunazirņi"
        return regex(p)
    }

    /// Folded once per recipe. " ; " keeps patterns from running from one ingredient into the next.
    struct Text {
        let parts: [String], all: String
        init(_ texts: [String]) {
            parts = texts.map { $0.precomposedStringWithCanonicalMapping.folded }
            all = parts.joined(separator: " ; ")
        }
    }

    static func contains(_ text: Text, _ rules: [Rule]) -> Bool {
        rules.contains { rule in
            switch rule {
            case .group(let g):
                guard found(g.hits, text.all) else { return false }   // most recipes: one look is enough
                return found(g.hits, strip(without, g.safe.map { strip($0, text.all) } ?? text.all))
            case .words(let typed, let words):
                return text.parts.contains { part in
                    guard words.allSatisfy({ found($0, part) }) else { return false }   // cheap test first
                    var t = part
                    for l in lookalikes where !typed.contains(l.word) { t = strip(l.pattern, t) }
                    t = strip(without, t)
                    return words.allSatisfy { found($0, t) }
                }
            }
        }
    }

    private static func found(_ r: NSRegularExpression, _ s: String) -> Bool {
        r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    private static func strip(_ r: NSRegularExpression, _ s: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
    }
}

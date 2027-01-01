/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Language identification: the writing system first, then frequent words and letters.
/// Short texts without any function word are not recognized.
module uim.platform.translation.domain.services.detection;

import std.uni : isAlpha, toLower;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Only the start of a text counts.
private enum size_t sampleLength = 4000;

private struct Profile {
  string language;
  string words; /// frequent words
  string letters; /// letters that few other languages have
}

private immutable Profile[] profiles = [
  Profile("en", "the and of to is in that for with this are you not be your have from was please it on by has will", ""),
  Profile("de", "der die das und ist nicht ein eine zu den mit von auf für sie wird werden im dem bitte sich es oder auch", "äöüß"),
  Profile("fr", "le la les et est des une un dans pour que qui pas sur vous avec ce du au sont votre cette ne", "éèêàçùœ"),
  Profile("es", "el la los las y es en que por para con una un del se no su está como más al este", "ñ¿¡óíú"),
  Profile("it", "il lo la gli e è di che per con una un non sono del della nel si questo questa le da", "èìòù"),
  Profile("pt", "o a os as e é de que para com uma um não do da em se por seu está são no na", "ãõçâ"),
  Profile("nl", "de het een en van is niet dat met voor op zijn te aan worden deze uw om door wordt", "ĳ"),
  Profile("sv", "och att det är som en på av för med den inte till ett har kan du från om", "åäö"),
  Profile("da", "og at det er som en på af for med den ikke til et har kan du fra om jeg", "æøå"),
  Profile("nb", "og at det er som en på av for med den ikke til et har kan du fra om jeg", "æøå"),
  Profile("fi", "ja on ei että se ole tämä joka mutta kun niin myös sen ovat oli tai kanssa", "äö"),
  Profile("pl", "i w nie na jest się to z do że jak dla przez są od oraz ten tego", "ąęłńśźż"),
  Profile("cs", "a je v na se že to s do pro jako by ale které není jsou nebo si", "ěřůčž"),
  Profile("sk", "a je v na sa že to s do pre ako by ale ktoré nie sú alebo si", "ľĺŕôäč"),
  Profile("hu", "a az és hogy nem egy is van meg ez csak de ha volt vagy már", "őűáé"),
  Profile("ro", "și în de la nu este cu pe un o care pentru din să sunt mai", "ășțâî"),
  Profile("tr", "ve bir bu için ile da de değil olarak daha çok var olan gibi ne veya", "ğışç"),
  Profile("hr", "i je u na se da za ne su od s kao koji ili biti nije", "čćđšž"),
  Profile("sl", "in je v na se da za ne so od s kot ki ali biti ni", "čšž"),
  Profile("et", "ja on ei et see ka oli kui ning mis või selle", "õäöü"),
  Profile("lv", "un ir ar no uz par ka kas nav tas vai šis", "āēīūģķļņ"),
  Profile("lt", "ir yra su iš į kad ne tai kaip arba šis bet", "ąčęėįšųū"),
  Profile("id", "dan yang di untuk dengan ini itu tidak dari dalam adalah akan pada atau", ""),
  Profile("vi", "và của là không có được cho một các này trong với", "ơưđạảấầẩậắ"),
];

/// The primary tag of the language of a text, "" if it cannot be recognized.
string detectLanguage(string text) {
  size_t[string] scripts;
  string[] words;
  auto word = appender!string;
  bool[dchar] seen;
  size_t n;

  void endWord() {
    if (word[].length)
      words ~= word[];
    word = appender!string;
  }

  foreach (dchar c; text) {
    if (++n > sampleLength)
      break;
    if (!c.isAlpha) {
      endWord();
      continue;
    }
    auto l = c.toLower;
    word ~= l;
    seen[l] = true;
    auto s = scriptOf(l);
    if (s.length)
      scripts[s]++;
  }
  endWord();
  if (scripts.length == 0)
    return "";
  // Japanese is written with Chinese characters, too; but Chinese has no kana
  auto script = "kana" in scripts ? "kana" : scripts.keys.sort.maxElement!(s => scripts[s]);

  bool any(string letters) {
    foreach (dchar c; letters)
      if (c in seen)
        return true;
    return false;
  }

  switch (script) {
  case "latin":
    return latinLanguage(words, seen);
  case "kana":
    return "ja";
  case "cyrillic":
    return any("іїєґ") ? "uk" : any("ѓќѕјљњџ") ? "mk" : any("ыэё") ? "ru" : any("ъ") || words.canFind("на") && words.canFind("се") ? "bg" : "ru";
  case "arabic":
    return any("ٹڈڑںے") ? "ur" : any("پچژگ") ? "fa" : "ar";
  default:
    return script; // written by one language of the catalogue only
  }
}

private string latinLanguage(const string[] words, const bool[dchar] seen) {
  string best;
  double most = 0;
  foreach (p; profiles) {
    auto known = p.words.split(" ");
    double score = words.count!(w => known.canFind(w));
    if (score == 0)
      continue;
    foreach (dchar c; p.letters)
      if (c in seen)
        score += 0.6;
    if (score > most) {
      most = score;
      best = p.language;
    }
  }
  return best;
}

/// "latin", "kana", "cyrillic", "arabic", or the language that owns the script.
private string scriptOf(dchar c) pure nothrow @nogc {
  if (c < 0x0250 || (c >= 0x1E00 && c <= 0x1EFF))
    return "latin";
  if (c >= 0x0370 && c <= 0x03FF)
    return "el";
  if (c >= 0x0400 && c <= 0x04FF)
    return "cyrillic";
  if (c >= 0x0590 && c <= 0x05FF)
    return "he";
  if (c >= 0x0600 && c <= 0x06FF)
    return "arabic";
  if (c >= 0x0900 && c <= 0x097F)
    return "hi";
  if (c >= 0x0980 && c <= 0x09FF)
    return "bn";
  if (c >= 0x0E00 && c <= 0x0E7F)
    return "th";
  if (c >= 0x3040 && c <= 0x30FF)
    return "kana";
  if ((c >= 0x3400 && c <= 0x4DBF) || (c >= 0x4E00 && c <= 0x9FFF))
    return "zh";
  if (c >= 0xAC00 && c <= 0xD7AF)
    return "ko";
  return "";
}

///
unittest {
  foreach (language, text; [
      "en": "Please save the changes before you close this window.", "de": "Bitte speichern Sie die Änderungen, bevor Sie das Fenster schließen.",
      "fr": "Veuillez enregistrer les modifications avant de fermer la fenêtre.", "es": "Guarde los cambios antes de cerrar la ventana, por favor.",
      "it": "Salvare le modifiche prima di chiudere questa finestra con il mouse.", "pl": "Zapisz zmiany i zamknij okno, aby nie stracić danych.",
      "nl": "Sla de wijzigingen op voor u het venster sluit.", "tr": "Lütfen pencereyi kapatmadan önce değişiklikleri kaydedin ve bir ad girin.",
      "ja": "変更を保存してください", "zh": "请保存更改", "ko": "변경 사항을 저장하십시오", "ru": "Сохраните изменения, чтобы вы не потеряли данные",
      "uk": "Збережіть зміни", "el": "Αποθηκεύστε", "ar": "احفظ التغييرات", "he": "שמור"
    ])
    assert(detectLanguage(text) == language, language ~ " taken for " ~ detectLanguage(text));
  assert(detectLanguage("") == "" && detectLanguage("12345 !?") == "" && detectLanguage("Xyzzy") == "");
}

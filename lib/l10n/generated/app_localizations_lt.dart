// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Lithuanian (`lt`).
class AppLocalizationsLt extends AppLocalizations {
  AppLocalizationsLt([String locale = 'lt']) : super(locale);

  @override
  String get appTitle => 'EchoChat';

  @override
  String get welcomeTitle => 'Sveiki atvykę į EchoChat';

  @override
  String get welcomeSubtitle =>
      'Vietinis Twitch ir Kick darbalaukio pokalbių klientas su 7TV, BTTV, FFZ ir sklandžiais 60fps jaustukais.';

  @override
  String get joinChannelShortcut => 'Atidaryti kanalą (Ctrl+T)';

  @override
  String get twitchLogin => 'Twitch prisijungimas';

  @override
  String get benchmarkSpike => '60fps testas';

  @override
  String get joinChannelTooltip => 'Atidaryti kanalą (Ctrl+T)';

  @override
  String get benchmarkTooltip => 'Phase 0 testas (5500 žin. @ 100/s)';

  @override
  String get settingsTooltip => 'Nustatymai ir paskyra';

  @override
  String get statusAnonymous => 'Anonimas';

  @override
  String get statusConnecting => 'Jungiamasi';

  @override
  String get statusReconnecting => 'Jungiamasi iš naujo';

  @override
  String get statusOffline => 'Neprisijungęs';

  @override
  String get settingsTitle => 'Nustatymai';

  @override
  String get sectionAccount => 'Paskyra';

  @override
  String get sectionAccountDesc =>
      'Prijunkite Twitch paskyrą, kad galėtumėte rašyti, moderuoti ir naudoti asmeninius jaustukus.';

  @override
  String get sectionAppearance => 'Išvaizda';

  @override
  String get sectionAppearanceDesc =>
      'Keiskite temą, akcento spalvą, kalbą ir pokalbių šrifto dydį.';

  @override
  String get sectionChat => 'Pokalbiai';

  @override
  String get sectionChatDesc =>
      'Valdykite žinučių išdėstymą, laiko žymas ir sustabdymą užvedus pelę.';

  @override
  String get sectionModeration => 'Moderavimas';

  @override
  String get sectionModerationDesc =>
      'Konfigūruokite greituosius moderavimo mygtukus prie žinučių.';

  @override
  String get twitchCardTitle => 'Prisijungti prie Twitch';

  @override
  String get twitchCardDesc =>
      'Skaityti pokalbius galima neprisijungus; prisijunkite norėdami rašyti ir moderuoti.';

  @override
  String get signInWithTwitch => 'Prisijungti per Twitch';

  @override
  String get signingIn => 'Jungiamasi…';

  @override
  String get connected => 'Prisijungta';

  @override
  String get signOut => 'Atsijungti';

  @override
  String get advanced => 'Išplėstiniai (paprastai nereikia)';

  @override
  String get cancel => 'Atšaukti';

  @override
  String get waitingForBrowserLogin =>
      'Laukiama prisijungimo naršyklėje (http://localhost:3000)…';

  @override
  String signedInAs(String login) {
    return 'Prisijungta kaip $login';
  }

  @override
  String get loginCancelled => 'Prisijungimas atšauktas.';

  @override
  String get themeLabel => 'Tema';

  @override
  String get themeSystem => 'Sistemos';

  @override
  String get themeDark => 'Tamsi';

  @override
  String get themeOled => 'OLED';

  @override
  String get themeLight => 'Šviesi';

  @override
  String get accentLabel => 'Akcento spalva';

  @override
  String get accentSystem => 'Sistemos akcentas';

  @override
  String get languageLabel => 'Kalba';

  @override
  String get languageSystem => 'Sistemos';

  @override
  String get fontSizeLabel => 'Šrifto dydis';

  @override
  String get showTimestamps => 'Rodyti laiko žymas';

  @override
  String get showTimestampsDesc =>
      'Rodyti VV:MM prieš kiekvieną pokalbio žinutę';

  @override
  String get alternatingRows => 'Kintantis eilučių fonas';

  @override
  String get alternatingRowsDesc => 'Subtilus kontrastas kas antrai žinutei';

  @override
  String get pauseOnHover => 'Stabdyti užvedus pelę';

  @override
  String get pauseOnHoverDesc =>
      'Sustabdyti slinkimą laikant žymeklį virš pokalbio';

  @override
  String get chatPauseModeLabel => 'Pokalbio pristabdymo režimas';

  @override
  String get chatPauseModeOnHover => 'Užvedus pelę';

  @override
  String get chatPauseModeOnlyWhenScrolledUp => 'Tik slenkant aukštyn';

  @override
  String get chatPauseModeDesc =>
      'Pasirinkite, ar stabdyti pokalbį užvedus pelę, ar tik slenkant aukštyn';

  @override
  String get showModButtons => 'Rodyti moderavimo mygtukus';

  @override
  String get showModButtonsDesc =>
      'Greiti trynimo, nutildymo ir blokavimo veiksmai prie žinučių';

  @override
  String get send => 'Siųsti';

  @override
  String get signIn => 'Prisijungti';

  @override
  String get emotePickerTooltip => 'Jaustukų pasirinkimas';

  @override
  String get kickReadOnlyHint => 'Kick pokalbiai (tik skaitymui)';

  @override
  String sendMessageHint(String channel) {
    return 'Rašyti į #$channel… (Tab — jaustukai/@vartotojai)';
  }

  @override
  String readOnlySignInHint(String channel) {
    return 'Tik skaitymui — prisijunkite prie Twitch, kad rašytumėte į #$channel';
  }

  @override
  String get tabToComplete => 'Tab užbaigti';

  @override
  String replyingTo(String user, String body) {
    return 'Atsakoma @$user: $body';
  }

  @override
  String get waitingForMessages => 'Laukiama žinučių…';

  @override
  String newMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count naujų žinučių',
      many: '$count naujų žinučių',
      few: '$count naujos žinutės',
      one: '$count nauja žinutė',
    );
    return '$_temp0';
  }

  @override
  String get scrollToBottom => 'Slinkti į apačią';

  @override
  String get chatPausedOnHover => 'Pokalbis pristabdytas (užvedus)';

  @override
  String get joinChannelTitle => 'Atidaryti kanalą';

  @override
  String get twitchChannelLabel => 'Twitch kanalo vardas';

  @override
  String get kickChannelLabel => 'Kick kanalo vardas';

  @override
  String get channelExampleHint => 'pvz. forsen, xqc, caedrel, sodapoppin';

  @override
  String get join => 'Prisijungti';

  @override
  String get searchEmotesHint => 'Ieškoti jaustukų…';

  @override
  String get pickerFav => '★ Mėgst.';

  @override
  String get pickerChannel => 'Kanalo';

  @override
  String get pickerPersonal => 'Asmeniniai';

  @override
  String get noFavEmotes =>
      'Dešiniu pelės mygtuku pridėkite jaustuką prie mėgstamų';

  @override
  String get noMatchingEmotes => 'Nerasta atitinkančių jaustukų';

  @override
  String get pickerFooterHint =>
      'Spustelėkite įterpti • Dešinys klavišas — mėgstami';

  @override
  String get signInToModerate =>
      'Prisijunkite prie Twitch, kad galėtumėte moderuoti.';

  @override
  String get waitingRoomId => 'Laukiama kanalo ID…';

  @override
  String get missingTargetUserId => 'Trūksta vartotojo ID.';

  @override
  String channelHistory(int count) {
    return 'Kanalo istorija ($count)';
  }

  @override
  String get noMessagesInSession => 'Šioje sesijoje žinučių dar nėra.';

  @override
  String get optionalModReason => 'Moderavimo priežastis (nebūtina)…';

  @override
  String timeoutLabel(String duration) {
    return 'Nutildymas: $duration';
  }

  @override
  String timeoutAction(String duration) {
    return 'Nutildyti $duration';
  }

  @override
  String get firstTimeChatter => 'Pirmą kartą pokalbyje';

  @override
  String get liveBadge => 'GYVAI';

  @override
  String get offlineBadge => 'NEPRISIJUNGĘS';

  @override
  String get channelPointsTooltip => 'Kanalo taškų likutis';

  @override
  String get claimBonusTooltip => 'Atsiimti kanalo taškų premiją';

  @override
  String get bonusClaimed => 'Premija atsiimta!';

  @override
  String get openStreamTooltip => 'Atidaryti transliaciją naršyklėje';

  @override
  String pinnedByLabel(String user) {
    return 'Prisegė $user';
  }

  @override
  String get collapsePinnedTooltip => 'Suskleisti prisegtą žinutę';

  @override
  String get expandPinnedTooltip => 'Išskleisti prisegtą žinutę';

  @override
  String get dismissPinnedTooltip => 'Paslėpti prisegtą žinutę';

  @override
  String get quickSwitcherTooltip => 'Perjungti kanalą (Ctrl+K)';

  @override
  String get quickSwitcherHint =>
      'Perjungti atidarytą kanalą arba prisijungti…';

  @override
  String get quickSwitcherEmpty => 'Nėra atidarytų kanalų';

  @override
  String quickSwitcherJoinChannel(String channel) {
    return 'Prisijungti prie #$channel';
  }

  @override
  String get searchChatHint => 'Ieškoti žinučių ar vartotojų…';

  @override
  String get searchNoMatches => 'Atitikmenų nėra';

  @override
  String get searchPrevTooltip => 'Ankstesnis atitikmuo (Shift+Enter)';

  @override
  String get searchNextTooltip => 'Kitas atitikmuo (Enter)';

  @override
  String get closeSearchTooltip => 'Uždaryti paiešką (Esc)';

  @override
  String get sectionHotkeys => 'Spartieji klavišai';

  @override
  String get sectionHotkeysDesc => 'Klavišų kombinacijos greitai navigacijai.';

  @override
  String get hotkeyCatTabs => 'Skirtukai';

  @override
  String get hotkeyCatNavigation => 'Navigacija';

  @override
  String get hotkeyCatChat => 'Pokalbis';

  @override
  String get hotkeyNewChannel => 'Prisijungti prie naujo kanalo';

  @override
  String get hotkeyCloseTab => 'Uždaryti dabartinį skirtuką';

  @override
  String get hotkeyNextTab => 'Kitas skirtukas';

  @override
  String get hotkeyPrevTab => 'Ankstesnis skirtukas';

  @override
  String get hotkeyJumpTab => 'Pereiti į skirtuką 1–8 (9 = paskutinis)';

  @override
  String get hotkeyQuickSwitcher => 'Greitas kanalų perjungiklis';

  @override
  String get hotkeySearchChat => 'Ieškoti aktyviame pokalbyje';

  @override
  String get hotkeyEmotePicker => 'Įjungti/išjungti emocijų pasirinkimą';

  @override
  String get hotkeyRecallHistory => 'Prisiminti išsiųstas žinutes';

  @override
  String get hotkeyOpenSettings => 'Atidaryti nustatymus';

  @override
  String get hotkeyClosePopups =>
      'Uždaryti iškylančius langus, paiešką ar atsakymą';

  @override
  String autoModQueueHeader(int count) {
    return 'AutoMod eilė ($count)';
  }

  @override
  String get autoModApprove => 'Patvirtinti';

  @override
  String get autoModDeny => 'Atmesti';

  @override
  String get modLogTitle => 'Moderavimo veiksmų žurnalas';

  @override
  String get modLogTooltip => 'Moderavimo veiksmų žurnalas';

  @override
  String get modLogEmpty => 'Šioje sesijoje moderavimo veiksmų nebuvo.';

  @override
  String get clearAll => 'Išvalyti';

  @override
  String get undoAction => 'Atšaukti';

  @override
  String get undoneBadge => 'Atšaukta';

  @override
  String reloginRequiredScopes(String scopes) {
    return 'Reikia prisijungti iš naujo — trūksta Twitch leidimų: $scopes';
  }

  @override
  String get reloginAction => 'Prisijungti iš naujo';

  @override
  String get shiftLongerTimeoutHint =>
      'Shift+spustelėjimas = ilgesnis nutildymas';

  @override
  String get unbanTooltip => 'Atblokuoti / nuimti nutildymą';

  @override
  String get unbanLabel => 'Atblokuoti';

  @override
  String get replyTooltip => 'Atsakyti';

  @override
  String get copyMessageTooltip => 'Kopijuoti žinutę';

  @override
  String get copyLabel => 'Kopijuoti';

  @override
  String get copiedToClipboard => 'Nukopijuota į iškarpinę';

  @override
  String get cmdTwitchOnly =>
      'Komandos su pasviruoju brūkšniu palaikomos tik Twitch kanaluose.';

  @override
  String get cmdSignInRequired =>
      'Prisijunkite prie Twitch, kad naudotumėte komandas.';

  @override
  String cmdUnknown(String cmd) {
    return 'Nežinoma komanda: $cmd';
  }

  @override
  String cmdUsageError(String usage) {
    return 'Naudojimas: $usage';
  }

  @override
  String cmdUserNotFound(String user) {
    return 'Vartotojas „$user“ nerastas.';
  }

  @override
  String cmdSuccess(String cmd) {
    return 'Komanda $cmd įvykdyta.';
  }

  @override
  String cmdFailed(String error) {
    return 'Komandos klaida: $error';
  }

  @override
  String get cmdDescBan => 'Užblokuoti vartotoją visam laikui';

  @override
  String get cmdDescUnban => 'Atblokuoti vartotoją';

  @override
  String get cmdDescTimeout => 'Laikinai nutildyti vartotoją';

  @override
  String get cmdDescUntimeout => 'Nuimti vartotojo nutildymą';

  @override
  String get cmdDescDelete => 'Ištrinti žinutę pagal ID';

  @override
  String get cmdDescClear => 'Išvalyti visas pokalbio žinutes';

  @override
  String get cmdDescSlow => 'Įjungti lėtąjį režimą (3–120s)';

  @override
  String get cmdDescSlowoff => 'Išjungti lėtąjį režimą';

  @override
  String get cmdDescFollowers => 'Įjungti tik sekėjų režimą';

  @override
  String get cmdDescFollowersoff => 'Išjungti tik sekėjų režimą';

  @override
  String get cmdDescSubscribers => 'Įjungti tik prenumeratorių režimą';

  @override
  String get cmdDescSubscribersoff => 'Išjungti tik prenumeratorių režimą';

  @override
  String get cmdDescEmoteonly => 'Įjungti tik emocijų režimą';

  @override
  String get cmdDescEmoteonlyoff => 'Išjungti tik emocijų režimą';

  @override
  String get cmdDescUniquechat => 'Įjungti unikalių žinučių režimą';

  @override
  String get cmdDescUniquechatoff => 'Išjungti unikalių žinučių režimą';

  @override
  String get cmdDescVip => 'Suteikti VIP statusą';

  @override
  String get cmdDescUnvip => 'Panaikinti VIP statusą';

  @override
  String get cmdDescMod => 'Priskirti moderatoriumi';

  @override
  String get cmdDescUnmod => 'Panaikinti moderatoriaus statusą';

  @override
  String get cmdDescRaid => 'Pradėti reidą į kitą kanalą';

  @override
  String get cmdDescUnraid => 'Atšaukti aktyvų reidą';

  @override
  String get cmdDescAnnounce => 'Išsiųsti paryškintą pranešimą';

  @override
  String get cmdDescShoutout => 'Paminėti kitą kanalą (shoutout)';

  @override
  String get cmdDescMarker => 'Sukurti transliacijos žymeklį';

  @override
  String get cmdDescMe => 'Išsiųsti veiksmo žinutę pasvirusiu šriftu';

  @override
  String get cmdDescBlock => 'Užblokuoti Twitch vartotoją';

  @override
  String get cmdDescUnblock => 'Atblokuoti Twitch vartotoją';

  @override
  String get sectionFilters => 'Filtrai ir draudžiami žodžiai';

  @override
  String get sectionFiltersDesc =>
      'Paryškinimas, slėpimas, ignoruojami vartotojai ir draudžiamų žodžių cenzūra.';

  @override
  String get filtersRulesTitle => 'Filtrų taisyklės';

  @override
  String get filtersIgnoreListTitle => 'Ignoruojamų sąrašas';

  @override
  String get filtersBanwordsTitle => 'Draudžiami žodžiai ir Blocked Terms';

  @override
  String get filtersJsonTitle => 'JSON importas / eksportas';

  @override
  String get filtersPatternHint =>
      'Šablonas (vartotojas, frazė, regex, ženklelis)…';

  @override
  String get filtersChannelOptionalHint => '#kanalas (nebūtina)';

  @override
  String get filtersIgnoreHint => 'Ignoruojamas vartotojo vardas…';

  @override
  String get filtersBanwordHint => 'Draudžiamas žodis arba regex…';

  @override
  String get filtersGlobalScope => 'Visiems';

  @override
  String get addLabel => 'Pridėti';

  @override
  String get filterTypeUser => 'Vartotojas';

  @override
  String get filterTypePhrase => 'Frazė';

  @override
  String get filterTypeBadge => 'Ženklelis';

  @override
  String get filterActionHide => 'Slėpti';

  @override
  String get filterActionHighlight => 'Paryškinti';

  @override
  String get filterActionSound => 'Garsas';

  @override
  String get filterActionMuteMentions => 'Nutildyti paminėjimus';

  @override
  String get banwordReplaceStars => 'Pakeisti į ***';

  @override
  String get banwordHideMessage => 'Slėpti žinutę';

  @override
  String get filtersSyncBlockedTerms =>
      'Sinchronizuoti kanalo Blocked Terms (mod.)';

  @override
  String get filtersSyncBlockedTermsDesc =>
      'Atsisiųsti kanalo Blocked Terms iš Twitch Helix į vietinius draudžiamus žodžius';

  @override
  String get filtersSyncNow => 'Sinchronizuoti aktyvų kanalą';

  @override
  String get filtersExportJson => 'Kopijuoti JSON';

  @override
  String get filtersImportJson => 'Importuoti JSON';

  @override
  String get filtersImportAction => 'Importuoti';

  @override
  String get filtersExportedClipboard =>
      'Filtrų JSON nukopijuotas į iškarpinę.';

  @override
  String get filtersImportedSuccess => 'Filtrai sėkmingai importuoti.';

  @override
  String get filtersImportError => 'Neteisingas JSON';

  @override
  String get filtersOpenTwitchChannelFirst =>
      'Pirmiausia atidarykite Twitch kanalo skirtuką.';

  @override
  String get settingsSearchHint => 'Ieškoti nustatymų…';

  @override
  String get sectionAbout => 'Apie';

  @override
  String get sectionAboutDesc => 'Programos versija ir platformos informacija.';

  @override
  String get emoteSizeLabel => 'Emocijų dydis';

  @override
  String get timestampFormatLabel => 'Laiko formatas';

  @override
  String get timestampOff => 'Išjungta';

  @override
  String get timestamp12h => '12 val.';

  @override
  String get showBadgesLabel => 'Rodyti ženklelius';

  @override
  String get showBadgesDesc =>
      'Rodyti kūrėjo, moderatoriaus, VIP, prenumeratoriaus ir 7TV ženklelius';

  @override
  String get replyThreadsLabel => 'Rodyti atsakymų gijas';

  @override
  String get replyThreadsDesc =>
      'Rodyti pradinės žinutės kontekstą virš atsakymų';

  @override
  String get mentionSoundLabel => 'Paminėjimo garsas';

  @override
  String get mentionSoundDesc =>
      'Groti subtilų įspėjimo garsą, kai kas nors jus pamini';

  @override
  String get deletedMessagesLabel => 'Moderatoriaus ištrintos žinutės';

  @override
  String get clearedChatMessagesLabel =>
      'Užblokuotų ar nutildytų naudotojų žinutės (CLEARCHAT)';

  @override
  String get deletedStrikeThrough => 'Rodyti pritemdytas ir perbrauktas';

  @override
  String get deletedHide => 'Slėpti';

  @override
  String get deletedShowNormally => 'Rodyti įprastai';

  @override
  String get msgLabelDeleted => 'ištrinta';

  @override
  String get msgLabelBanned => 'užblokuotas';

  @override
  String msgLabelTimedOut(String duration) {
    return 'nutildytas $duration';
  }

  @override
  String get messageLimitLabel => 'Žinučių istorijos riba skirtukui';

  @override
  String get cmdDescChatters => 'Atidaryti kanalo žiūrovų sąrašą';

  @override
  String get hotkeyChatterList => 'Rodyti/slėpti žiūrovų sąrašą';

  @override
  String get chattersTooltip => 'Žiūrovų sąrašas (Ctrl+L)';

  @override
  String chattersTitle(String channel) {
    return 'Žiūrovai - $channel';
  }

  @override
  String get chattersRefresh => 'Atnaujinti';

  @override
  String get chattersSearchHint => 'Filtruoti žiūrovus…';

  @override
  String chattersUpdatedAt(String time) {
    return 'Atnaujinta $time';
  }

  @override
  String get chattersLoading => 'Kraunamas sąrašas…';

  @override
  String get chattersEmpty => 'Dar nematyti jokie žiūrovai.';

  @override
  String get chattersNoMatches => 'Atitikmenų nerasta.';

  @override
  String get chattersCopyName => 'Kopijuoti vardą';

  @override
  String get chattersMention => 'Paminėti pokalbyje';

  @override
  String get chattersRoleBroadcaster => 'Transliuotojas';

  @override
  String get chattersRoleStaff => 'Personalas / Adminai';

  @override
  String get chattersRoleModerators => 'Moderatoriai';

  @override
  String get chattersRoleVips => 'VIP';

  @override
  String get chattersRoleChatters => 'Žiūrovai';

  @override
  String get chattersFallbackKick =>
      'Rodomi paskutiniai šios sesijos žiūrovai. Kick neteikia pilno žiūrovų sąrašo API.';

  @override
  String get chattersFallbackSignIn =>
      'Rodomi paskutiniai šios sesijos žiūrovai. Prisijunkite prie Twitch, kad matytumėte pilną sąrašą, jei moderuojate šį kanalą.';

  @override
  String get chattersFallbackMissingScope =>
      'Reikia prisijungti iš naujo dėl moderator:read:chatters leidimo. Rodomi paskutiniai sesijos žiūrovai.';

  @override
  String get chattersFallbackNotMod =>
      'Rodomi paskutiniai šios sesijos žiūrovai. Pilnas Twitch žiūrovų sąrašas prieinamas tik transliuotojui ir moderatoriams.';

  @override
  String chattersFallbackError(String error) {
    return 'Nepavyko įkelti pilno sąrašo ($error). Rodomi paskutiniai žiūrovai.';
  }

  @override
  String get hotkeyPressKeys => 'Paspauskite klavišus…';

  @override
  String get hotkeyRecordHint =>
      'Spustelėkite veiksmą ir paspauskite naują klavišų kombinaciją. Esc – atšaukti.';

  @override
  String hotkeyConflict(String shortcut, String action) {
    return '$shortcut jau priskirta veiksmui „$action“.';
  }

  @override
  String get hotkeyRequiresModifier =>
      'Naudokite Ctrl arba Alt (arba funkcinį klavišą), kad netrukdytų rašyti teksto laukuose.';

  @override
  String hotkeyReservedShortcut(String shortcut) {
    return '$shortcut rezervuota teksto redagavimui ir negali būti priskirta iš naujo.';
  }

  @override
  String get hotkeyResetAction => 'Atstatyti kombinaciją';

  @override
  String get hotkeyResetAll => 'Atstatyti visus';

  @override
  String get hotkeyFixedShortcuts => 'Integruotos kombinacijos';

  @override
  String get closeEmotePickerOutside =>
      'Uždaryti jaustukų pasirinkimą spustelėjus išorėje';

  @override
  String get closeEmotePickerOutsideDesc =>
      'Automatiškai uždaryti jaustukų langą spustelėjus bet kur už jo ribų';

  @override
  String get smoothScrollingLabel => 'Sklandus slinkimas';

  @override
  String get smoothScrollingDesc =>
      'Sušvelnina pelės ratuko, klaviatūros ir automatinį slinkimą. Jutiklinis kilimėlis ir slankjuostės tempimas išlieka tiesioginiai.';

  @override
  String get smoothScrollingOff => 'Išjungta';

  @override
  String get smoothScrollingSmooth => 'Sklandus';

  @override
  String get smoothScrollingVerySmooth => 'Labai sklandus';

  @override
  String get emoteHoverPreviewLabel => 'Jaustuko peržiūra užvedus';

  @override
  String get emoteHoverPreviewDesc =>
      'Rodyti iškylančią kortelę užvedus žymeklį ant jaustukų pokalbyje ir pasirinkimo lange';

  @override
  String get emotePreviewSizeLabel => 'Peržiūros dydis';

  @override
  String get emotePreviewSizeSmall => 'Mažas';

  @override
  String get emotePreviewSizeMedium => 'Vidutinis';

  @override
  String get emotePreviewSizeLarge => 'Didelis';

  @override
  String get emotePreviewDelayLabel => 'Peržiūros delsa';

  @override
  String get emotePreviewDelayInstant => 'Iškart';

  @override
  String get emotePreviewDelayShort => 'Trumpa';

  @override
  String get emotePreviewDelayNormal => 'Įprasta';

  @override
  String emoteTypeChannel(String provider) {
    return 'Kanalo $provider jaustukas';
  }

  @override
  String emoteTypeGlobal(String provider) {
    return 'Visuotinis $provider jaustukas';
  }

  @override
  String emoteTypePersonal(String provider) {
    return 'Asmeninis $provider jaustukas';
  }

  @override
  String emoteTypeGeneric(String provider) {
    return '$provider jaustukas';
  }

  @override
  String emotePreviewBy(String author) {
    return 'Autorius: $author';
  }

  @override
  String get deviceLoginTitle => 'Prisijungti per Twitch';

  @override
  String get deviceLoginStepHint =>
      'Įveskite kodą, paspauskite „Authorize“ ir grįžkite čia.';

  @override
  String get deviceLoginRequestingCode =>
      'Gaunamas prisijungimo kodas iš Twitch…';

  @override
  String get deviceLoginCodeLabel => 'Jūsų aktyvinimo kodas';

  @override
  String get deviceLoginCopyCode => 'Kopijuoti kodą';

  @override
  String get deviceLoginCodeCopied => 'Kodas nukopijuotas į iškarpinę';

  @override
  String get deviceLoginOpenActivate => 'Atidaryti twitch.tv/activate';

  @override
  String get deviceLoginWaiting => 'Laukiama patvirtinimo…';

  @override
  String deviceLoginExpiresIn(String time) {
    return 'Galioja dar $time';
  }

  @override
  String get deviceLoginTryAgain => 'Bandyti dar kartą';

  @override
  String get deviceLoginCopyDetails => 'Kopijuoti detales';

  @override
  String get deviceLoginDetailsCopied => 'Detalės nukopijuotos';

  @override
  String get authErrNoInternet =>
      'Nepavyko pasiekti Twitch. Patikrinkite interneto ryšį ir bandykite dar kartą.';

  @override
  String get authErrCodeExpired =>
      'Prisijungimo kodo galiojimas baigėsi nebaigus patvirtinimo.';

  @override
  String get authErrAccessDenied => 'Prieiga buvo atmesta Twitch pusėje.';

  @override
  String get authErrInvalidClientId =>
      'Twitch atmetė Client ID. Patikrinkite, ar jis užregistruotas kaip Public klientas.';

  @override
  String get authErrUnexpected => 'Twitch grąžino netikėtą atsakymą.';

  @override
  String get authErrRefreshFailed =>
      'Jūsų Twitch sesija pasibaigė. Prisijunkite iš naujo.';

  @override
  String get authErrTransient =>
      'Twitch laikinai nepasiekiamas. EchoChat išsaugos sesiją ir bandys dar kartą automatiškai.';

  @override
  String get authReconnectingStatus => 'Bandoma atkurti sesiją…';

  @override
  String get authCopyDiagnosticLog => 'Kopijuoti diagnostikos žurnalą';

  @override
  String get authDiagnosticLogCopied => 'Diagnostikos žurnalas nukopijuotas';

  @override
  String get animationsLabel => 'Animacijos';

  @override
  String get animationsFull => 'Pilnos';

  @override
  String get animationsReduced => 'Sumažintos';

  @override
  String get animationsOff => 'Išjungtos';

  @override
  String get animationsDesc =>
      'Valdo sąsajos perėjimus ir pokalbio nustatymų animacijas. Atsižvelgia į OS judesio mažinimo nustatymą.';

  @override
  String get inactiveTabsLabel => 'Neaktyvios kortelės';

  @override
  String get inactiveTabsFull => 'Pilnos';

  @override
  String get inactiveTabsAvatarOnly => 'Tik avataras';

  @override
  String get inactiveTabsDesc =>
      'Neaktyviose kortelėse rodyti tik kanalo avatarą, kad kortelių juostoje tilptų daugiau kanalų.';

  @override
  String get modCannotBanModOrBroadcaster =>
      'Negalite užblokuoti ar skirti pertraukos moderatoriui arba transliuotojui';

  @override
  String get modLogFailedBadge => 'NEPAVYKO';

  @override
  String get accountAdd => 'Pridėti paskyrą';

  @override
  String get accountSwitch => 'Perjungti';

  @override
  String get accountActive => 'Aktyvi';

  @override
  String get accountSwitching => 'Perjungiama paskyra…';

  @override
  String get accountSwitchTooltip => 'Perjungti arba tvarkyti Twitch paskyras';

  @override
  String get accountRememberPerChannelLabel =>
      'Prisiminti paskyrą kiekvienam kanalui';

  @override
  String get accountRememberPerChannelDesc =>
      'Automatiškai perjungti į kanale naudotą paskyrą pasirinkus jo skirtuką.';

  @override
  String get deviceLoginCopyLink => 'Kopijuoti nuorodą';

  @override
  String get deviceLoginLinkCopied => 'Nuoroda nukopijuota';

  @override
  String get deviceLoginOtherAccountNote =>
      '„Twitch“ prisijungia su ta paskyra, kuri šiuo metu prijungta jūsų naršyklėje. Norėdami pridėti kitą paskyrą, pirmiausia prisijunkite prie jos svetainėje twitch.tv arba atidarykite aktyvinimo nuorodą privačiame lange.';
}

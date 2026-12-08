import '../models/flood_level.dart';

enum AppLanguage { en, ms }

/// All user-facing text in English and Bahasa Melayu.
///
/// Level names follow the JPS terms: Normal, Waspada, Amaran, Bahaya.
class S {
  const S(this.lang);
  final AppLanguage lang;

  bool get _ms => lang == AppLanguage.ms;
  String _t(String en, String ms) => _ms ? ms : en;

  // Navigation
  String get navHome => _t('Home', 'Utama');
  String get navStations => _t('Stations', 'Stesen');
  String get navMap => _t('Map', 'Peta');
  String get navSettings => _t('Settings', 'Tetapan');

  // Levels
  String levelName(FloodLevel l) => switch (l) {
        FloodLevel.normal => _t('Normal', 'Normal'),
        FloodLevel.alert => _t('Alert', 'Waspada'),
        FloodLevel.warning => _t('Warning', 'Amaran'),
        FloodLevel.danger => _t('Danger', 'Bahaya'),
      };

  String levelAdvice(FloodLevel l) => switch (l) {
        FloodLevel.normal => _t(
            'The river is at a normal level. No action needed.',
            'Paras sungai normal. Tiada tindakan diperlukan.'),
        FloodLevel.alert => _t(
            'The water is rising. Stay alert and follow official updates.',
            'Paras air meningkat. Sentiasa berwaspada dan ikuti makluman rasmi.'),
        FloodLevel.warning => _t(
            'Get ready to leave. Move important documents and valuables to a higher place. Charge your phone.',
            'Bersedia untuk berpindah. Alihkan dokumen penting dan barang berharga ke tempat tinggi. Cas telefon anda.'),
        FloodLevel.danger => _t(
            'Leave now. Go to the nearest relief centre (PPS). Do not walk or drive through flood water. Call 999 in an emergency.',
            'Pindah sekarang. Pergi ke Pusat Pemindahan Sementara (PPS) terdekat. Jangan berjalan atau memandu melalui air banjir. Hubungi 999 jika kecemasan.'),
      };

  // Home
  String get myStation => _t('My station', 'Stesen saya');
  String get waterLevel => _t('Water level', 'Paras air');
  String get whatToDo => _t('What you should do', 'Apa yang perlu dilakukan');
  String get levelsTitle => _t('River levels', 'Paras sungai');
  String usualLevel(String m) => _t('Usual level $m', 'Paras biasa $m');
  String get updated => _t('Updated', 'Dikemas kini');
  String get sampleData => _t('Sample data', 'Data contoh');
  String get demoValue => _t('Demo value', 'Nilai demo');
  String get changeStation => _t('Change station', 'Tukar stesen');
  String get locationOff =>
      _t('Location is off. Turn it on in Settings to get alerts where you are.',
          'Lokasi dimatikan. Hidupkan dalam Tetapan untuk menerima amaran di tempat anda.');
  String get locationWaiting => _t('Finding your location…', 'Mencari lokasi anda…');
  String inZone(String km, String radius) => _t(
      'You are $km km away. You are INSIDE the $radius km alert zone.',
      'Anda $km km dari stesen. Anda BERADA DALAM zon amaran $radius km.');
  String outZone(String km, String radius) => _t(
      'You are $km km away, outside the $radius km alert zone.',
      'Anda $km km dari stesen, di luar zon amaran $radius km.');
  String atStation(String radius) => _t(
      'You are at this station, INSIDE the $radius km alert zone.',
      'Anda berada di stesen ini, DALAM zon amaran $radius km.');
  String liveAsOf(String time) => _t('Live · as of $time', 'Langsung · pada $time');
  String readingOf(String when) => _t('Reading of $when', 'Bacaan pada $when');
  String get demoValueNote => _t('Demo value (not real)', 'Nilai demo (bukan sebenar)');
  String get showLevels => _t('Show all levels', 'Tunjuk semua paras');
  String get hideLevels => _t('Hide levels', 'Sembunyi paras');
  String get legend => _t('Legend', 'Petunjuk');
  String get myStationMap => _t('My station', 'Stesen saya');
  String get allStations => _t('All stations', 'Semua stesen');
  String get youAreHere => _t('You are here', 'Anda di sini');
  String kmAway(String km) => _t('$km km away', '$km km dari sini');
  String get pretendingHere => _t(
      'Demo: pretending you are at this station.',
      'Demo: berpura-pura anda berada di stesen ini.');
  String get sourceJps => 'JPS InfoBanjir';
  String officialName(String n) => _t('JPS station: $n', 'Stesen JPS: $n');
  String observedBy(String when) =>
      _t('Observed · JPS InfoBanjir · $when', 'Dicerap · JPS InfoBanjir · $when');
  String get noReading => _t('No live reading yet', 'Belum ada bacaan langsung');
  String get noReadingBody => _t(
      'The level will appear here once the first JPS reading arrives. Pull down to refresh.',
      'Paras akan dipaparkan sebaik sahaja bacaan JPS pertama diterima. Tarik ke bawah untuk muat semula.');
  String readingStale(int hours) => _t(
      'This reading is $hours h old. The river may have changed since. Check InfoBanjir and follow the authorities.',
      'Bacaan ini berusia $hours jam. Paras sungai mungkin telah berubah. Semak InfoBanjir dan ikuti arahan pihak berkuasa.');

  // Weather (MET Malaysia)
  String get weatherTitle => _t('Weather forecast', 'Ramalan cuaca');
  String metSource(String district) =>
      _t('MET Malaysia · $district district', 'MET Malaysia · Daerah $district');
  String get today => _t('Today', 'Hari ini');
  String get morning => _t('Morning', 'Pagi');
  String get afternoon => _t('Afternoon', 'Petang');
  String get night => _t('Night', 'Malam');
  String get nextDays => _t('Next days', 'Hari seterusnya');
  String get showAllDays => _t('Show all 7 days', 'Tunjuk semua 7 hari');
  String get showFewerDays => _t('Show fewer days', 'Tunjuk kurang hari');
  String get weatherLoading => _t('Loading forecast…', 'Memuatkan ramalan…');
  String get weatherFailed => _t(
      'Could not load the forecast. Check your internet connection.',
      'Ramalan tidak dapat dimuatkan. Semak sambungan internet anda.');
  String get retry => _t('Try again', 'Cuba lagi');
  String offlineForecast(String when) => _t(
      'Could not reach MET Malaysia. Showing the forecast saved at $when.',
      'Tidak dapat menghubungi MET Malaysia. Menunjukkan ramalan yang disimpan pada $when.');
  String get rainNoteToday => _t(
      'Heavy rain or thunderstorms expected today. River levels can rise quickly. Keep checking this app.',
      'Hujan lebat atau ribut petir dijangka hari ini. Paras sungai boleh naik dengan cepat. Sentiasa semak aplikasi ini.');
  String get rainNoteSoon => _t(
      'Heavy rain or thunderstorms expected in the next few days. River levels may rise.',
      'Hujan lebat atau ribut petir dijangka beberapa hari lagi. Paras sungai mungkin naik.');
  String forecastText(String metMalay, String Function(String) toEnglish) =>
      _ms ? metMalay : toEnglish(metMalay);
  String weekday(DateTime d) => (_ms
      ? const ['Isnin', 'Selasa', 'Rabu', 'Khamis', 'Jumaat', 'Sabtu', 'Ahad']
      : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])[d.weekday - 1];
  String shortDate(DateTime d) {
    const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const ms = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ogo', 'Sep', 'Okt', 'Nov', 'Dis'];
    return '${d.day} ${(_ms ? ms : en)[d.month - 1]}';
  }

  // LSTM forecast
  String get forecastTitle => _t('River level forecast', 'Ramalan paras sungai');
  String get forecastSubtitle => _t('FloodSense forecast (computer model) · next 12 hours',
      'Ramalan FloodSense (model komputer) · 12 jam akan datang');
  String get forecastCaveat => _t(
      'A computer prediction, not an official JPS reading. It may miss sudden rises.',
      'Ramalan komputer, bukan bacaan rasmi JPS. Ia mungkin terlepas kenaikan mendadak.');
  String get predictedLevels => _t('Predicted level', 'Paras ramalan');
  String trendRising(String metres) => _t('Rising, +$metres', 'Naik, +$metres');
  String trendFalling(String metres) => _t('Falling, −$metres', 'Turun, −$metres');
  String get trendSteady => _t('Steady', 'Stabil');
  String get predictedIn6 => _t('Predicted in 6 h', 'Ramalan dalam 6 jam');
  String get errorBand => _t('Typical error', 'Ralat biasa');
  String get demoForecastNote => _t(
      'Demo mode changes the current level only. This forecast still uses real data.',
      'Mod demo hanya mengubah paras semasa. Ramalan ini masih menggunakan data sebenar.');
  String get forecastNotConnected => _t(
      'Live forecast is not connected yet.',
      'Ramalan langsung belum disambungkan.');
  String get forecastLoading => _t('Loading forecast…', 'Memuatkan ramalan…');
  String get forecastFailed => _t(
      'Could not load the forecast. Check your internet connection.',
      'Ramalan tidak dapat dimuatkan. Semak sambungan internet anda.');
  String forecastReach(String level, String time, String metres) => _t(
      'Expected to reach $level around $time ($metres).',
      'Dijangka mencapai paras $level sekitar $time ($metres).');
  String forecastStay(String level, String metres, String time) => _t(
      'Expected to stay $level. Highest: $metres around $time.',
      'Dijangka kekal $level. Tertinggi: $metres sekitar $time.');
  String inHours(int h) => _t('In $h h', 'Dalam $h jam');
  String get observedLabel => _t('Observed', 'Dicerap');
  String get forecastLabel => _t('Predicted', 'Ramalan');
  String forecastStale(int hours) => _t(
      'This forecast is $hours h old. The forecasting computer may be offline.',
      'Ramalan ini berusia $hours jam. Komputer ramalan mungkin di luar talian.');
  String forecastCached(String when) => _t(
      'Offline: showing the forecast saved at $when.',
      'Luar talian: menunjukkan ramalan yang disimpan pada $when.');
  String forecastAccuracy(String e6, String e12) => _t(
      'Typical error: ±$e6 m at 6 h, ±$e12 m at 12 h.',
      'Ralat biasa: ±$e6 m pada 6 jam, ±$e12 m pada 12 jam.');
  String get liveData => _t('Live data', 'Data langsung');
  String get nowShort => _t('Now', 'Kini');

  // Stations
  String get stationsTitle => _t('River stations', 'Stesen sungai');
  String get tapToChoose =>
      _t('Tap a station to make it your station.', 'Tekan stesen untuk jadikan stesen anda.');
  String get setAsMyStation => _t('Make this my station', 'Jadikan stesen saya');

  // Map
  String get mapTitle => _t('Station map', 'Peta stesen');
  String get you => _t('You', 'Anda');
  String get alertZone => _t('Alert zone', 'Zon amaran');

  // Settings
  String get settingsTitle => _t('Settings', 'Tetapan');
  String get language => _t('Language', 'Bahasa');
  String get textSize => _t('Text size', 'Saiz teks');
  String get sizeNormal => _t('Normal', 'Biasa');
  String get sizeLarge => _t('Large', 'Besar');
  String get sizeXL => _t('Extra large', 'Sangat besar');
  String get textPreview => _t('This is how text will look.', 'Beginilah rupa teks.');
  String get locationTracking => _t('Track my location', 'Jejak lokasi saya');
  String get locationTrackingHint => _t(
      'Keeps checking where you are, even when the app is in the background, so you are warned when you are near a flooding river.',
      'Sentiasa menyemak lokasi anda, walaupun aplikasi di latar belakang, supaya anda diberi amaran apabila berada dekat sungai yang banjir.');
  String get alertMyStation =>
      _t('Always alert me about my station', 'Sentiasa beri amaran tentang stesen saya');
  String get alertMyStationHint => _t(
      'Get alerts for your chosen station even when you are far away (for example, your family\'s area).',
      'Terima amaran untuk stesen pilihan anda walaupun anda jauh (contohnya, kawasan keluarga anda).');
  String get sectionDisplay => _t('Display', 'Paparan');
  String get sectionAlerts => _t('Alerts', 'Pemberitahuan');
  String get sectionAbout => _t('About', 'Perihal');
  String get learnMore => _t('Learn more', 'Ketahui lanjut');
  String get close => _t('Close', 'Tutup');
  String get alertMyStationShort =>
      _t('Even when you are far away from it.', 'Walaupun anda jauh dari stesen itu.');
  String get demoModeShort => _t(
      'Sample stations and manual levels, for presentations.',
      'Stesen contoh dan paras manual, untuk pembentangan.');
  String get aboutTitle => _t('About & data sources', 'Perihal & sumber data');
  String get aboutSubtitle => _t('Sources, disclaimer, version', 'Sumber, penafian, versi');
  String get disclaimer => _t(
      'FloodSense is not an official JPS warning. Follow instructions from the authorities.',
      'FloodSense bukan amaran rasmi JPS. Ikuti arahan pihak berkuasa.');
  String get dataSources => _t('Data sources', 'Sumber data');
  String get creditLevels => _t(
      'River levels and stage thresholds: Department of Irrigation and Drainage Malaysia (JPS), Public InfoBanjir.',
      'Paras sungai dan paras amaran: Jabatan Pengairan dan Saliran Malaysia (JPS), Public InfoBanjir.');
  String get creditForecast => _t(
      'River level forecast: FloodSense LSTM computer model, trained on JPS readings with Open-Meteo tide data. It is a student research prototype.',
      'Ramalan paras sungai: model komputer LSTM FloodSense, dilatih dengan bacaan JPS dan data pasang surut Open-Meteo. Ia prototaip penyelidikan pelajar.');
  String get creditWeather => _t(
      'Weather: Malaysian Meteorological Department (MET Malaysia), via data.gov.my.',
      'Cuaca: Jabatan Meteorologi Malaysia (MET Malaysia), melalui data.gov.my.');
  String get creditMap => _t('Map: © OpenStreetMap contributors.', 'Peta: © penyumbang OpenStreetMap.');
  String version(String v) => _t('Version $v', 'Versi $v');
  String get demoMode => _t('Demo mode', 'Mod demo');
  String get demoModeHint => _t(
      'Shows sample stations and lets you change water levels by hand, to show how alerts work.',
      'Memaparkan stesen contoh dan membolehkan anda mengubah paras air, untuk menunjukkan cara amaran berfungsi.');
  String get demoTag => _t('[DEMO]', '[DEMO]');
  String get demoBanner => _t('DEMO MODE · not real data', 'MOD DEMO · bukan data sebenar');
  String get demoTurnOff => _t('Turn off', 'Matikan');
  String get permissionDenied => _t(
      'Location permission was refused. Allow it in your phone settings.',
      'Kebenaran lokasi ditolak. Benarkan dalam tetapan telefon anda.');
  String get openSettings => _t('Open phone settings', 'Buka tetapan telefon');

  // Web version (evaluation build in a browser)
  String get permissionDeniedWeb => _t(
      'Location permission was refused. Allow location for this site in your browser settings, then reload the page.',
      'Kebenaran lokasi ditolak. Benarkan lokasi untuk laman ini dalam tetapan pelayar anda, kemudian muat semula halaman.');
  String get locationTrackingHintWeb => _t(
      'Checks where you are while this page is open, so you are warned when you are near a flooding river.',
      'Menyemak lokasi anda semasa halaman ini dibuka, supaya anda diberi amaran apabila berada dekat sungai yang banjir.');
  String get webLimits => _t(
      'Web version: alerts appear only while this page is open. Phone notifications and background location need the Android app.',
      'Versi web: amaran hanya dipaparkan semasa halaman ini dibuka. Pemberitahuan telefon dan lokasi di latar belakang memerlukan aplikasi Android.');

  // Demo
  String get demoTitle => _t('Demo controls', 'Kawalan demo');
  String get demoStation => _t('Station', 'Stesen');
  String get setLevel => _t('Jump to a level', 'Lompat ke paras');
  String get slideLevel => _t('Or slide the water level', 'Atau gelongsor paras air');
  String get playScenario => _t('Play rising flood', 'Main banjir meningkat');
  String get stopScenario => _t('Stop', 'Henti');
  String get playHint => _t(
      'Raises the water step by step from now to Danger. You get an alert at each new level.',
      'Menaikkan air sedikit demi sedikit hingga Bahaya. Anda menerima amaran pada setiap paras baharu.');
  String get pretendHere => _t('Pretend I am at this station', 'Berpura-pura saya di stesen ini');
  String get pretendHereHint => _t(
      'Puts you inside the station\'s alert zone without moving.',
      'Meletakkan anda dalam zon amaran stesen tanpa bergerak.');
  String get testAlert => _t('Test alert outside the app', 'Uji amaran di luar aplikasi');
  String get testAlertHint => _t(
      'Sets this station to Danger after 10 seconds. Leave the app (or lock the phone) to see the alert arrive like a real one.',
      'Menetapkan stesen ini ke Bahaya selepas 10 saat. Keluar dari aplikasi (atau kunci telefon) untuk melihat amaran tiba seperti yang sebenar.');
  String testAlertCountdown(int seconds) => _t(
      'Leave the app now. Alert in $seconds s.',
      'Keluar dari aplikasi sekarang. Amaran dalam $seconds saat.');
  String get testAlertWeb => _t('Test alert in 10 seconds', 'Uji amaran dalam 10 saat');
  String get testAlertHintWeb => _t(
      'Sets this station to Danger after 10 seconds. In the web version the alert appears on this page, not as a phone notification.',
      'Menetapkan stesen ini ke Bahaya selepas 10 saat. Dalam versi web, amaran dipaparkan pada halaman ini, bukan sebagai pemberitahuan telefon.');
  String testAlertCountdownWeb(int seconds) => _t('Alert in $seconds s.', 'Amaran dalam $seconds saat.');
  String get resetAll => _t('Reset all to real data', 'Set semula ke data sebenar');
  String get realReading => _t('Real reading', 'Bacaan sebenar');

  // Alert screen
  String alertTitle(FloodLevel l) => switch (l) {
        FloodLevel.danger => _t('FLOOD DANGER', 'BAHAYA BANJIR'),
        FloodLevel.warning => _t('FLOOD WARNING', 'AMARAN BANJIR'),
        _ => _t('FLOOD ALERT', 'WASPADA BANJIR'),
      };
  String alertBody(String station, String level, String metres) => _t(
      '$station is at $level level ($metres m).',
      '$station berada pada paras $level ($metres m).');
  String get understood => _t('I understand', 'Saya faham');
  String get trackingNotifTitle => _t('FloodSense is on', 'FloodSense aktif');
  String get trackingNotifBody => _t(
      'Watching for floods near you', 'Memantau banjir berhampiran anda');
}

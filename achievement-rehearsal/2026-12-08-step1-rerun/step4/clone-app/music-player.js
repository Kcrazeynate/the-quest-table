// Music player, extracted from app.js (lines 13704-14841, v258).
// This is the full Music section: moods, tracks, playback, sync across
// devices, Auto mode, vote-to-skip, and the DM mode selector.
//
// It does NOT run standalone. It lives inside the app's initApp() and
// depends on the surrounding app: db (Supabase client), campaignId(),
// campaignIntId(), musicMainRowId()/musicSkipRowId(), and the DOM.
// Related HTML: index.html #music-panel (floating pop-out, line ~1220)
// and #tab-music (the Music tab, line ~741). Related CSS: styles.css
// (.music-panel, .music-mode-row).

  // ---------- Music ----------

  // Ambient music, synced across phones by mood only. Each phone plays its
  // own copy of the audio files from the site; only the "which mood" signal
  // travels through Supabase. The DM picks the mood by hand, the battle
  // tracker flips to combat when a fight starts and back when it ends.
  // MP3 only. Tracks live under assets/music/ and are added by Nathan;
  // until he adds them the lists are empty and the player shows that.
  var MUSIC_MOODS = [
    { id: "opening", label: "Opening", desc: "Before the story starts, setup time" },
    { id: "travel", label: "Travel", desc: "On the road north" },
    { id: "combat", label: "Combat", desc: "A fight is on" },
    { id: "dungeon", label: "Dungeon", desc: "Scary / underground" },
    { id: "town", label: "Town / Tavern", desc: "Riverton" },
    { id: "rest", label: "Rest / Camp", desc: "Campfire rest" }
  ];
  // Track lists per mood. A track is { file, title, gain }. Files are MP3s
  // under assets/music/. gain is a per-track loudness level; each track's
  // loudness was measured (ffmpeg loudnorm, integrated LUFS) and gain is set
  // so all tracks play at the same perceived level as the quietest track
  // (Old Creek Grove, -18.5 LUFS): a loud track gets a gain below 1, a
  // quiet one stays at 1. Measured: Voyages of the Valiant -13.4 LUFS,
  // To Crush Your Enemies -18.3 LUFS, Black Shadow -14.8 LUFS,
  // Magical Forest -14.8 LUFS, Old Creek Grove -18.5 LUFS,
  // The North Wind -14.3 LUFS, Trouble's Theme -15.8 LUFS,
  // Scholars of Mysterious Arts -17.7 LUFS, The Herd -27.3 LUFS.
  // Medieval Kitchen -14.8 LUFS, The Ascendancy Festival -19.6 LUFS,
  // Eldemmor's Market -16.5 LUFS, Lockwood -22.5 LUFS,
  // Blood Magic -19.9 LUFS, The House of Pleasures -16.3 LUFS,
  // Underworld -17.0 LUFS.
  // Louis -17.5 LUFS, Out of the Nest -16.4 LUFS, Oarsmarket -18.0 LUFS,
  // The Ogier -14.1 LUFS, March of the Heroes -14.7 LUFS,
  // Protecting Neverwinter -11.6 LUFS.
  // Trollocs -9.9 LUFS, The Valleys of Death -23.9 LUFS,
  // Emerald Spear -16.8 LUFS, Spiralling Down -22.9 LUFS.
  // Valleys of Death and Spiralling Down are quiet outliers; boosted to
  // a safe peak of -1.5 dBTP (1.64 and 1.48), landing about 1 dB below
  // the reference instead of fully matching, to avoid clipping.
  // The Herd is a quiet outlier; its true peak is -10.5 dBTP, so its gain
  // is boosted to 2.76 to match, peaking at -1.7 dBTP, no clipping.
  // Lockwood is also boosted (1.58, peak -1.4 dBTP) for the same reason.
  // Tracks only slightly quieter than the reference (Ascendancy Festival,
  // Blood Magic) stay at 1.0; the difference is barely noticeable.
  // Track sync: music_state also carries track (the file now playing) and
  // started_at (when it started). The first phone to start a track writes
  // both; the other phone follows that track at the right offset, so both
  // hear the same song together. A phone that is paused never follows on
  // its own; it joins the shared track when Play is tapped.
  // Add entries here when more files arrive.
  // Treblo batch 2026-11-25: The Gathering Light -15.6 LUFS, While You Settle In -14.4 LUFS, The Gathering of Heroes -14.3 LUFS, Riverton -14.5 LUFS, As They Settle In -14.1 LUFS, Dripping Through the Catacombs -14.2 LUFS, Oubliette Echoes -14.7 LUFS, Relentless -13.9 LUFS, Riverton Hearth -14.9 LUFS, The Damp Halls of Durnholm -14.4 LUFS, The Dungeon -14.2 LUFS, The Gatekeeper's Halls -15.3 LUFS, The Hearth of Riverton -17.0 LUFS, By the Fire in Riverton -17.9 LUFS, Riverton Celebration -13.8 LUFS, Riverton Revelry -13.8 LUFS, The Hearth at Riverton -13.4 LUFS, Town of Riverton -13.9 LUFS, Town of Riverton (Violin) -14.8 LUFS, A Moment's Rest on the Road -15.9 LUFS, By the Campfire -14.2 LUFS, Descent into the Forgotten Crypt -14.2 LUFS.
  var MUSIC_TRACKS = {
    opening: [
      { file: "assets/music/opening-voyages-of-the-valiant.mp3", title: "Voyages of the Valiant", gain: 0.55 },
      { file: "assets/music/opening-louis.mp3", title: "Louis", gain: 0.89 },
      { file: "assets/music/opening-out-of-the-nest.mp3", title: "Out of the Nest", gain: 0.78 },

      { file: "assets/music/opening-the-gathering-light.mp3", title: "The Gathering Light", gain: 0.72 },
      { file: "assets/music/opening-while-you-settle-in.mp3", title: "While You Settle In", gain: 0.63 },
      { file: "assets/music/opening-the-gathering-of-heroes.mp3", title: "The Gathering of Heroes", gain: 0.62 },
    ],
    travel: [
      { file: "assets/music/travel-the-north-wind.mp3", title: "The North Wind", gain: 0.62 },
      { file: "assets/music/travel-troubles-theme.mp3", title: "Trouble's Theme", gain: 0.73 },
      { file: "assets/music/travel-scholars-of-mysterious-arts.mp3", title: "Scholars of Mysterious Arts", gain: 0.91 },
      { file: "assets/music/travel-the-herd.mp3", title: "The Herd", gain: 2.76 },
      { file: "assets/music/travel-the-valleys-of-death.mp3", title: "The Valleys of Death", gain: 1.64 },
      { file: "assets/music/travel-emerald-spear.mp3", title: "Emerald Spear", gain: 0.83 },

      { file: "assets/music/travel-the-road-goes-ever-on.mp3", title: "The Road Goes Ever On", gain: 0.61 },
      { file: "assets/music/travel-the-road-goes-ever-on-north-by-foot.mp3", title: "The Road Goes Ever On (North by Foot)", gain: 0.61 },
      { file: "assets/music/travel-pine-forests-in-the-morning-sun.mp3", title: "Pine Forests in the Morning Sun", gain: 0.63 },
    ],
    combat: [
      { file: "assets/music/combat-to-crush-your-enemies.mp3", title: "To Crush Your Enemies", gain: 0.98 },
      { file: "assets/music/combat-black-shadow.mp3", title: "Black Shadow", gain: 0.66 },
      { file: "assets/music/combat-march-of-the-heroes.mp3", title: "March of the Heroes", gain: 0.65 },
      { file: "assets/music/combat-protecting-neverwinter.mp3", title: "Protecting Neverwinter", gain: 0.45 },
      { file: "assets/music/combat-trollocs.mp3", title: "Trollocs", gain: 0.37 },

      { file: "assets/music/combat-riverton.mp3", title: "Riverton", gain: 0.63 },
      { file: "assets/music/combat-battle-against-unrivaled-combatants.mp3", title: "Battle Against Unrivaled Combatants", gain: 0.62 },
      { file: "assets/music/combat-the-skirmish-in-the-keep.mp3", title: "The Skirmish in the Keep", gain: 0.58 },
      { file: "assets/music/combat-the-siege-of-night-battle-at-the-gates.mp3", title: "The Siege of Night - Battle at the Gates", gain: 0.59 },
      { file: "assets/music/combat-the-siege-of-night-siege-of-the-undead.mp3", title: "The Siege of Night - Siege of the Undead", gain: 0.63 },
      { file: "assets/music/combat-the-siege-of-night-shadows-over-the-erdtree.mp3", title: "The Siege of Night - Shadows over the Erdtree", gain: 0.64 },
    ],
    dungeon: [
      { file: "assets/music/dungeon-blood-magic.mp3", title: "Blood Magic", gain: 1.0 },
      { file: "assets/music/dungeon-the-house-of-pleasures.mp3", title: "The House of Pleasures", gain: 0.78 },
      { file: "assets/music/dungeon-underworld.mp3", title: "Underworld", gain: 0.85 },
      { file: "assets/music/dungeon-spiralling-down.mp3", title: "Spiralling Down", gain: 1.48 },

      { file: "assets/music/dungeon-as-they-settle-in.mp3", title: "As They Settle In", gain: 0.6 },
      { file: "assets/music/dungeon-dripping-through-the-catacombs.mp3", title: "Dripping Through the Catacombs", gain: 0.61 },
      { file: "assets/music/dungeon-oubliette-echoes.mp3", title: "Oubliette Echoes", gain: 0.64 },
      { file: "assets/music/dungeon-relentless.mp3", title: "Relentless", gain: 0.59 },
      { file: "assets/music/dungeon-riverton-hearth.mp3", title: "Riverton Hearth", gain: 0.66 },
      { file: "assets/music/dungeon-the-damp-halls-of-durnholm.mp3", title: "The Damp Halls of Durnholm", gain: 0.63 },
      { file: "assets/music/dungeon-the-dungeon.mp3", title: "The Dungeon", gain: 0.61 },
      { file: "assets/music/dungeon-the-gatekeepers-halls.mp3", title: "The Gatekeeper's Halls", gain: 0.69 },
      { file: "assets/music/dungeon-the-hearth-of-riverton.mp3", title: "The Hearth of Riverton", gain: 0.84 },
      { file: "assets/music/dungeon-the-siege-of-night-desolate-battlefield.mp3", title: "The Siege of Night - Desolate Battlefield", gain: 0.63 },
      { file: "assets/music/dungeon-the-siege-of-night-the-witch.mp3", title: "The Siege of Night - The Witch", gain: 0.61 },
      { file: "assets/music/dungeon-the-siege-of-night-ominous-presence.mp3", title: "The Siege of Night - Ominous Presence", gain: 0.65 },
    ],
    town: [
      { file: "assets/music/town-medieval-kitchen.mp3", title: "Medieval Kitchen", gain: 0.65 },
      { file: "assets/music/town-the-ascendancy-festival.mp3", title: "The Ascendancy Festival", gain: 1.0 },
      { file: "assets/music/town-eldemmors-market.mp3", title: "Eldemmor's Market", gain: 0.8 },
      { file: "assets/music/town-lockwood.mp3", title: "Lockwood", gain: 1.58 },
      { file: "assets/music/town-oarsmarket.mp3", title: "Oarsmarket", gain: 0.95 },
      { file: "assets/music/town-the-ogier.mp3", title: "The Ogier", gain: 0.61 },

      { file: "assets/music/town-by-the-fire-in-riverton.mp3", title: "By the Fire in Riverton", gain: 0.93 },
      { file: "assets/music/town-riverton-celebration.mp3", title: "Riverton Celebration", gain: 0.58 },
      { file: "assets/music/town-riverton-revelry.mp3", title: "Riverton Revelry", gain: 0.59 },
      { file: "assets/music/town-the-hearth-at-riverton.mp3", title: "The Hearth at Riverton", gain: 0.56 },
      { file: "assets/music/town-town-of-riverton.mp3", title: "Town of Riverton", gain: 0.59 },
      { file: "assets/music/town-town-of-riverton-alt.mp3", title: "Town of Riverton (Violin)", gain: 0.65 },
    ],
    rest: [
      { file: "assets/music/rest-magical-forest.mp3", title: "Magical Forest", gain: 0.66 },
      { file: "assets/music/rest-old-creek-grove.mp3", title: "Old Creek Grove", gain: 1.0 },

      { file: "assets/music/rest-a-moments-rest-on-the-road.mp3", title: "A Moment's Rest on the Road", gain: 0.74 },
      { file: "assets/music/rest-by-the-campfire.mp3", title: "By the Campfire", gain: 0.61 },
      { file: "assets/music/rest-descent-into-the-forgotten-crypt.mp3", title: "Descent into the Forgotten Crypt", gain: 0.61 },
    ]
  };
  var MUSIC_FADE_MS = 4000;
  var musicMood = "opening";
  // DM mode override: the music pop-out's mode selector lets the DM
  // pick a mood by hand instead of the automatic one. null means Auto:
  // the mood follows the automatic logic (a battle flips it to combat,
  // and it returns to the mood from before the fight when the fight
  // ends). A picked mood is per-device and clears when the campaign
  // is switched. A fight still flips to combat while a pick is active,
  // and the pick comes back when the fight ends.
  var musicMoodManual = null;
  try {
    var savedManual = localStorage.getItem("hub-music-manual-mood");
    if (savedManual && MUSIC_TRACKS.hasOwnProperty(savedManual)) musicMoodManual = savedManual;
  } catch (e) { /* storage unavailable: defaults to Auto */ }
  var musicReady = false;
  var musicPlaying = false;
  var musicVolume = 0.7;
  var musicQueue = [];
  var musicQueuePos = 0;
  var musicAudioA = null;
  var musicAudioB = null;
  var musicActive = "A";
  var musicCurrentTitle = "";
  var musicCurrentGain = 1;
  var musicLastFile = "";
  var musicAdvancing = false;
  var musicPreCombatMood = null;
  // Shared track sync: the music_state row names the track currently
  // playing and when it started, so both phones play the same song
  // together instead of each shuffling its own track within the mood.
  // musicSharedTrack / musicSharedStartedAt are the latest values from
  // the row; musicCurrentFile is the file this phone is playing now.
  // musicSharedPlaying is the row's playing flag (null when unknown):
  // the other phone paused when it is false.
  var musicSharedTrack = null;
  var musicSharedStartedAt = null;
  var musicSharedPlaying = null;
  var musicCurrentFile = "";
  try {
    var mv = parseFloat(localStorage.getItem("hub-music-volume"));
    if (!isNaN(mv) && mv >= 0 && mv <= 1) musicVolume = mv;
  } catch (e) { /* storage unavailable: defaults stand */ }

  // Songs turned off in the Music tab, kept on this device. The shuffle
  // never picks them, and a shared track the other phone picked is
  // skipped too, so a turned-off song never plays on this device.
  // There is no shared place to keep the list: music_state has no
  // spare column and no DDL access exists, so each phone keeps its
  // own list and the two phones can disagree.
  var musicDisabled = [];
  try {
    var savedDisabled = JSON.parse(localStorage.getItem("hub-music-disabled") || "[]");
    if (Array.isArray(savedDisabled)) musicDisabled = savedDisabled.filter(function (f) { return typeof f === "string"; });
  } catch (e) { musicDisabled = []; }
  function musicIsDisabled(file) { return musicDisabled.indexOf(file) !== -1; }
  function musicSetDisabled(file, off) {
    var i = musicDisabled.indexOf(file);
    if (off && i === -1) musicDisabled.push(file);
    if (!off && i !== -1) musicDisabled.splice(i, 1);
    try { localStorage.setItem("hub-music-disabled", JSON.stringify(musicDisabled)); } catch (e) { /* ignore */ }
  }

  // Web Audio volume: iPhone ignores an audio element's `volume`
  // property entirely, so the slider cannot change it that way. Routing
  // each element through its own GainNode does control it, because the
  // gain is applied inside the audio graph. The elements themselves stay
  // at full volume and the GainNode does all the levelling (slider,
  // crossfade, per-track gain). The files are same-origin, so there is no
  // CORS problem. If Web Audio is unavailable the helpers below fall back
  // to the element volume, which works on desktop.
  var musicAudioCtx = null;
  var musicGainA = null;
  var musicGainB = null;
  function musicGainForEl(el) {
    if (!el) return null;
    if (el === musicAudioA) return musicGainA;
    if (el === musicAudioB) return musicGainB;
    return null;
  }
  function musicSetElVolume(el, v) {
    if (!el) return;
    var g = musicGainForEl(el);
    var val = Math.max(0, Math.min(1, v));
    if (g) {
      try { g.gain.value = val; } catch (e) {}
    } else {
      try { el.volume = val; } catch (e) {}
    }
  }
  function musicGetElVolume(el) {
    if (!el) return 0;
    var g = musicGainForEl(el);
    if (g) {
      try { return g.gain.value; } catch (e) { return 0; }
    }
    try { return el.volume; } catch (e) { return 0; }
  }
  // Audio session: on iOS, Web Audio is muted by the silent switch and
  // the AudioContext is suspended in the background unless the page opts
  // into the playback audio session. Setting navigator.audioSession.type
  // to "playback" on the first user gesture (and re-asserting it when a
  // track starts) is the sanctioned web way to ask iOS to treat this as
  // music playback. It is version-dependent and is known to fail in
  // standalone home-screen apps on some iOS versions, so it is a try, not
  // a guarantee. The v59 plain-element handoff is removed: starting
  // playback after the page is already hidden does not work reliably.
  function musicSetAudioSession() {
    try {
      if (navigator.audioSession) navigator.audioSession.type = "playback";
    } catch (e) { /* unsupported browser, ignore */ }
  }
  function musicMoodLabel(id) {
    var m = MUSIC_MOODS.find(function (x) { return x.id === id; });
    return m ? m.label : id;
  }
  // Perceptual volume: the slider feels even across its travel, with
  // finer control at the quiet end, and it never reaches silence. The
  // floor is the quietest the slider goes; Mute and Pause are for
  // turning the sound off, not the slider.
  function musicSliderGain() {
    var v = Math.max(0, Math.min(1, musicVolume));
    return 0.05 + 0.95 * v * v;
  }
  function musicEffectiveVolume() {
    return musicSliderGain();
  }
  function musicTargetVolume() {
    return Math.max(0, Math.min(1, musicEffectiveVolume() * musicCurrentGain));
  }
  // Media Session (lock screen / Control Center): wire Play and Pause to
  // the same functions as the hub buttons, so a pause from the lock
  // screen is a real pause (musicPlaying false) and the auto-resume
  // below does not fight it. Also shows the track title on the lock
  // screen. Set once when the audio elements are created.
  function musicSetupMediaSession() {
    try {
      if (!("mediaSession" in navigator)) return;
      navigator.mediaSession.setActionHandler("play", function () { musicStart(); });
      navigator.mediaSession.setActionHandler("pause", function () { musicPause(); });
      navigator.mediaSession.setActionHandler("previoustrack", function () { musicAdvance(); });
      navigator.mediaSession.setActionHandler("nexttrack", function () { musicAdvance(); });
    } catch (e) { /* unsupported, ignore */ }
  }
  function musicUpdateMediaSession() {
    try {
      if (!("mediaSession" in navigator) || !("MediaMetadata" in window)) return;
      navigator.mediaSession.metadata = new MediaMetadata({
        title: musicCurrentTitle || musicMoodLabel(musicMood),
        artist: "The Quest Table",
        album: musicMoodLabel(musicMood)
      });
    } catch (e) { /* ignore */ }
  }
  // Resume after an interruption (another app playing audio, such as a
  // voice note, pauses this page's audio). After an interruption the
  // AudioContext stays suspended and the element stays paused, so neither
  // comes back on its own. Keep trying to resume the context and restart
  // the element. Both calls are safe to attempt while another app still
  // holds the session: they fail silently and the watchdog retries.
  // The context resume is attempted even when the element is already
  // playing, because a playing element through a suspended context is
  // silent, and the sound only returns once the context is running.
  // Only runs when musicPlaying is true, so a deliberate pause (hub
  // button or lock screen) is never resumed.
  function musicResumeIfInterrupted() {
    if (!musicPlaying) return;
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (!el) return;
    if (musicAudioCtx && musicAudioCtx.state !== "running") {
      try {
        var rp = musicAudioCtx.resume();
        if (rp && rp.catch) rp.catch(function () {});
      } catch (e) {}
    }
    if (el.paused) {
      var p = el.play();
      if (p && p.catch) p.catch(function () {});
    }
  }
  function musicEnsureAudio() {
    if (!musicAudioA) {
      musicAudioA = new Audio();
      musicAudioA.preload = "auto";
      musicAudioB = new Audio();
      musicAudioB.preload = "auto";
      musicAudioA.addEventListener("ended", musicOnTrackEnded);
      musicAudioB.addEventListener("ended", musicOnTrackEnded);
      musicAudioA.addEventListener("timeupdate", musicMaybeAdvance);
      musicAudioB.addEventListener("timeupdate", musicMaybeAdvance);
      // Route each element through its own GainNode so the volume can be
      // controlled on iPhone, which ignores the element volume. One
      // MediaElementSource per element, created once here. If Web Audio
      // is unavailable, the volume helpers fall back to the element
      // volume and the elements play at their own level.
      try {
        var AC = window.AudioContext || window.webkitAudioContext;
        if (AC) {
          musicAudioCtx = new AC();
          musicAudioCtx.addEventListener("statechange", function () {
            musicResumeIfInterrupted();
          });
          var srcA = musicAudioCtx.createMediaElementSource(musicAudioA);
          var srcB = musicAudioCtx.createMediaElementSource(musicAudioB);
          musicGainA = musicAudioCtx.createGain();
          musicGainB = musicAudioCtx.createGain();
          srcA.connect(musicGainA);
          srcB.connect(musicGainB);
          musicGainA.connect(musicAudioCtx.destination);
          musicGainB.connect(musicAudioCtx.destination);
        }
      } catch (e) {
        musicAudioCtx = null;
        musicGainA = null;
        musicGainB = null;
      }
      // Volumes are set only when the elements are created. Setting them
      // here on every track change used to cut the playing track to 0
      // before its fade-out ran; the crossfade handles the handover now.
      // When a GainNode is doing the levelling the element itself stays
      // at full volume; when there is no GainNode the helper sets the
      // element volume instead.
      musicSetElVolume(musicAudioA, musicTargetVolume());
      musicSetElVolume(musicAudioB, 0);
      musicSetupMediaSession();
      // Watchdog: if the music should be playing but the element is
      // paused (interrupted by another app's audio), resume it once the
      // context is running again. Runs every few seconds as a safety net
      // for interruptions whose statechange does not fire.
      setInterval(musicResumeIfInterrupted, 3000);
      // Resume on return. After an interruption, iOS will not let a
      // timer wake the audio session back up on its own: it needs a user
      // action. So also try whenever the page becomes visible again
      // (switching back to Safari) and whenever the window gets focus.
      // The pointerdown listener that was here is gone: it fired on the
      // Play button tap itself and fought the button's own toggle, so
      // after an interruption a tap resumed the track and the click
      // then paused it again, and the music would not start.
      document.addEventListener("visibilitychange", function () {
        if (!document.hidden) { musicResumeIfInterrupted(); musicResyncTick(); }
      });
      window.addEventListener("focus", function () { musicResumeIfInterrupted(); musicResyncTick(); });
    }
    return musicActive === "A" ? musicAudioA : musicAudioB;
  }
  function musicOtherEl() {
    return musicActive === "A" ? musicAudioB : musicAudioA;
  }
  // A fade-in re-reads the live target volume on every tick, so dragging
  // the volume slider mid-fade is honoured instead of being overwritten by
  // the target from when the fade started. A fade-out always heads to 0
  // and pauses the element at the end; a fade-in never pauses, even if
  // the user mutes mid-fade (it just plays silently).
  function musicFade(el, to, ms) {
    if (!el) return;
    var from = musicGetElVolume(el);
    var steps = Math.max(1, Math.round(ms / 50));
    var i = 0;
    var isFadeOut = (to === 0);
    var timer = setInterval(function () {
      i++;
      var target = isFadeOut ? 0 : musicTargetVolume();
      musicSetElVolume(el, from + (target - from) * (i / steps));
      if (i >= steps) {
        clearInterval(timer);
        musicSetElVolume(el, target);
        if (isFadeOut) el.pause();
      }
    }, 50);
  }
  function musicShuffleQueue(mood) {
    var tracks = MUSIC_TRACKS[mood] || [];
    // Turned-off songs never enter the queue, so the shuffle never
    // picks them. If every track in the mood is off, the queue is
    // empty and the next pick returns null (nothing to play).
    var idx = tracks.map(function (_, i) { return i; }).filter(function (i) { return !musicIsDisabled(tracks[i].file); });
    for (var i = idx.length - 1; i > 0; i--) {
      var j = Math.floor(Math.random() * (i + 1));
      var t = idx[i]; idx[i] = idx[j]; idx[j] = t;
    }
    // Never play the same track twice in a row across a reshuffle: if the
    // new queue would open with the track that just played, swap it with
    // the next one. A one-track list just replays (the only exception).
    if (idx.length > 1 && musicLastFile && tracks[idx[0]] && tracks[idx[0]].file === musicLastFile) {
      var tmp = idx[0]; idx[0] = idx[1]; idx[1] = tmp;
    }
    musicQueue = idx;
    musicQueuePos = 0;
  }
  function musicNextTrack() {
    var tracks = MUSIC_TRACKS[musicMood] || [];
    if (!tracks.length) return null;
    // Skip any turned-off track still sitting in an older queue, so a
    // song turned off mid-mood never plays. Reshuffles filter them
    // out up front; this is the safety net for a queue built before
    // the song was turned off.
    for (;;) {
      if (!musicQueue.length || musicQueuePos >= musicQueue.length) {
        musicShuffleQueue(musicMood);
        if (!musicQueue.length) return null;
      }
      var track = tracks[musicQueue[musicQueuePos]];
      musicQueuePos++;
      if (!musicIsDisabled(track.file)) {
        musicLastFile = track.file;
        return track;
      }
    }
  }
  // Share the track this phone just started, so the other phone follows
  // it instead of shuffling its own. Fire and forget; the Realtime
  // update carries it to the other phone, and this phone ignores its
  // own write because the shared track then matches what it is playing.
  async function musicWriteTrackState(track) {
    if (!musicReady || !track) return;
    var now = new Date().toISOString();
    musicSharedTrack = track.file;
    musicSharedStartedAt = Date.parse(now);
    try {
      await db.from("music_state").update({ track: track.file, started_at: now, updated_at: now }).eq("campaign_id", campaignId()).eq("id", musicMainRowId());
    } catch (e) { /* offline: the other phone just picks its own track */ }
  }
  // Which phone this is, for the music-start notification (Milo is
  // Nathan's phone, Sylvie is Angela's). Read from the roller dropdown,
  // which the hub already sets per device.
  function musicDeviceName() {
    var roller = null;
    try {
      var sel = $("dice-roller");
      if (sel && sel.value) roller = sel.value;
    } catch (e) {}
    if (!roller) {
      try { roller = window.localStorage.getItem("hub-dice-roller"); } catch (e) {}
    }
    return roller || null;
  }
  // Tell the shared state whether music is playing, so the other phone
  // can be notified when music starts. A separate update from the track
  // write, so it fails silently (and the track sync keeps working) until
  // the playing and started_by columns exist in the database.
  async function musicWritePlaying(playing) {
    if (!musicReady) return;
    try {
      var patch = { playing: !!playing, updated_at: new Date().toISOString() };
      if (playing) patch.started_by = musicDeviceName();
      await db.from("music_state").update(patch).eq("campaign_id", campaignId()).eq("id", musicMainRowId());
    } catch (e) { /* columns not added yet, or offline: ignore */ }
  }
  // Join the track the other phone already started, at the right offset
  // so both phones hear the same song together. Returns true when it
  // started a follow. A phone that is paused never follows on its own;
  // it only follows when it is already playing or when Play is tapped.
  function musicFollowShared(cut) {
    if (!musicSharedTrack || !musicSharedStartedAt) return false;
    // The other phone picked a song this phone has turned off: do not
    // follow it. The caller then picks from this phone's own queue,
    // which skips turned-off songs, and shares that pick instead.
    if (musicIsDisabled(musicSharedTrack)) return false;
    if (musicSharedTrack === musicCurrentFile) return false;
    var tracks = MUSIC_TRACKS[musicMood] || [];
    var track = null;
    for (var i = 0; i < tracks.length; i++) if (tracks[i].file === musicSharedTrack) track = tracks[i];
    if (!track) return false; // the shared track is from another mood
    var offset = (Date.now() - musicSharedStartedAt) / 1000;
    if (offset < 0) offset = 0;
    if (offset > 600) return false; // stale: the track is long over
    musicPlayTrack(track, offset, true, cut);
    return true;
  }
  // Nathan's switch rule: switching campaigns while music is playing
  // treats it like a pause and resyncs to wherever the music is playing
  // in that campaign. Always join the shared track at its offset, even
  // when it is the same file this phone is already playing (re-seek to
  // the shared position) and even when the offset is old: the seek in
  // musicPlayTrack starts from 0 when the offset is past the track's
  // length, so it is the same song at least.
  function musicForceFollowShared() {
    if (!musicSharedTrack || !musicSharedStartedAt) return false;
    if (musicIsDisabled(musicSharedTrack)) return false;
    var tracks = MUSIC_TRACKS[musicMood] || [];
    var track = null;
    for (var i = 0; i < tracks.length; i++) if (tracks[i].file === musicSharedTrack) track = tracks[i];
    if (!track) return false; // the shared track is from another mood
    var offset = (Date.now() - musicSharedStartedAt) / 1000;
    if (offset < 0) offset = 0;
    musicPlayTrack(track, offset, true);
    return true;
  }
  // Skip vote: no one person can skip a song for the group on their
  // own, but if more than half of the real players vote to skip, the
  // track advances. The voting pool is the real players only (Nathan
  // and Angela, as Milo and Sylvie); the DM-run companions do not
  // vote. Votes live in a second music_state row (id 2) so both
  // phones see the same count: track names the song the votes apply
  // to, and started_by holds the voter names as a JSON list. A vote
  // for a song that already ended is ignored, so votes reset whenever
  // the track changes. Tapping again removes your vote.
  // The skip voting pool is this campaign's real players (their
  // character short names). The couples campaign keeps Milo and
  // Sylvie; a new campaign uses its own players' names. The DM-run
  // companions do not vote.
  function musicSkipVoters() {
    if (campaignId() === COUPLES_CAMPAIGN_ID) return ["Milo", "Sylvie"];
    var names = (charPlayers || []).filter(function (p) { return !isNpcPlayer(p.player); }).map(function (p) {
      var c = charByPlayer[p.player];
      return shortCharName(c && c.name ? c.name : p.label);
    });
    return names.length ? names : ["Milo", "Sylvie"];
  }
  var musicSkipVotes = [];
  var musicSkipTrack = null;
  var musicSkipVoter = null;

  // Which real player is using this phone. The push label names the
  // phone's owner (like detectDeviceRoller); the roller is the
  // fallback. Companions and the DM are not real players, so a vote
  // under one of those names does not count toward the skip.
  async function musicVoterName() {
    if (musicSkipVoter) return musicSkipVoter;
    // The vote pool and my own vote label come from this campaign's
    // characters. The music panel can open before the Characters tab
    // ever loaded, so load them here when nothing is cached yet; a
    // solo campaign otherwise falls back to Milo and Sylvie and the
    // one player's vote never counts.
    if (!Object.keys(charByPlayer).length) await loadCharacters();
    var voter = null;
    // My own character's name is the most reliable vote label.
    var myChar = charByPlayer[myPlayerKey()];
    if (!myChar && currentUser) {
      // Same ownership rule as the guess: the stored key can be
      // missing or stale when it was guessed from the email, so
      // fall back to the character this account owns in this
      // campaign. Without this the vote falls through to the dice
      // roller name (Milo, from the couples campaign) and does not
      // count toward this campaign's pool.
      var keys = Object.keys(charByPlayer);
      for (var i = 0; i < keys.length; i++) {
        var c = charByPlayer[keys[i]];
        if (c && c.user_id === currentUser.id) { myChar = c; break; }
      }
    }
    if (myChar) voter = shortCharName(myChar.name);
    if (!voter) {
      try {
        if (typeof pushRegistration !== "undefined" && pushRegistration) {
          var sub = await pushRegistration.pushManager.getSubscription();
          if (sub) {
            var res = await db.from("push_subscriptions").select("label").eq("campaign_id", campaignId()).eq("endpoint", sub.endpoint).limit(1);
            if (res.data && res.data.length) {
              var label = String(res.data[0].label || "").toLowerCase();
              if (campaignId() === COUPLES_CAMPAIGN_ID) {
                if (label.indexOf("nathan") !== -1) voter = "Milo";
                else if (label.indexOf("angela") !== -1) voter = "Sylvie";
              }
            }
          }
        }
      } catch (e) {}
    }
    if (!voter) {
      var roller = musicDeviceName();
      if (roller) voter = roller;
    }
    musicSkipVoter = voter || "Someone";
    return musicSkipVoter;
  }

  function musicSkipCount() {
    var seen = {};
    var n = 0;
    var voters = musicSkipVoters();
    musicSkipVotes.forEach(function (v) {
      if (voters.indexOf(v) !== -1 && !seen[v]) { seen[v] = true; n++; }
    });
    return n;
  }

  function musicUpdateSkipButton() {
    var btn = document.querySelector("[data-music-skip]");
    if (!btn) return;
    var n = musicSkipCount();
    var voted = musicSkipVoter && musicSkipVotes.indexOf(musicSkipVoter) !== -1;
    btn.textContent = (voted ? "Voted" : "Vote to skip") + " (" + n + "/" + musicSkipVoters().length + ")";
    btn.classList.toggle("voted", !!voted);
  }

  async function musicLoadSkipVotes() {
    await musicVoterName();
    try {
      var res = await db.from("music_state").select("track, started_by").eq("campaign_id", campaignId()).eq("id", musicSkipRowId()).single();
      if (res.error || !res.data) { musicSkipVotes = []; musicSkipTrack = null; }
      else {
        var track = res.data.track || null;
        var voters = [];
        try {
          var parsed = JSON.parse(res.data.started_by || "[]");
          if (Array.isArray(parsed)) voters = parsed.filter(function (v) { return typeof v === "string"; });
        } catch (e) {}
        // Votes only apply to the song they were cast for. A stored
        // vote for a song that already ended is stale and ignored.
        var current = musicCurrentFile || musicSharedTrack;
        if (track && current && track !== current) { musicSkipVotes = []; musicSkipTrack = null; }
        else { musicSkipVotes = voters; musicSkipTrack = track; }
      }
    } catch (e) { musicSkipVotes = []; musicSkipTrack = null; }
    musicUpdateSkipButton();
    musicCheckSkip();
  }

  async function musicWriteSkipVotes(voters, track) {
    try {
      var now = new Date().toISOString();
      await db.from("music_state").upsert(
        { id: musicSkipRowId(), campaign_id: campaignId(), mood: "skip-votes", track: track, started_by: JSON.stringify(voters), playing: false, updated_at: now },
        { onConflict: "id" }
      );
    } catch (e) { /* offline: the vote is lost until the next refresh */ }
  }

  async function musicToggleSkipVote() {
    var voter = await musicVoterName();
    var track = musicCurrentFile || musicSharedTrack;
    if (!track) return;
    // Re-read first, so a vote the other phone just cast is not lost.
    await musicLoadSkipVotes();
    // The re-read may have flushed a pending skip, so the track may
    // have moved on. Re-read it before casting the vote.
    track = musicCurrentFile || musicSharedTrack;
    if (!track) return;
    if (musicSkipTrack !== track) { musicSkipVotes = []; musicSkipTrack = track; }
    var i = musicSkipVotes.indexOf(voter);
    if (i !== -1) musicSkipVotes.splice(i, 1);
    else musicSkipVotes.push(voter);
    musicUpdateSkipButton();
    await musicWriteSkipVotes(musicSkipVotes, track);
    await musicLoadSkipVotes();
  }

  async function musicCheckSkip() {
    if (!musicReady) return;
    var track = musicCurrentFile || musicSharedTrack;
    if (!track) return;
    if (musicSkipTrack !== track) return;
    // A majority skips: more than half the voters. One player in a
    // solo campaign skips on their own, and two of three skip without
    // waiting on the third. (This used to need every voter, so a
    // single vote in a two-player campaign did nothing.)
    if (musicSkipCount() * 2 <= musicSkipVoters().length) return;
    // Majority voted: clear the votes first, then advance. Clearing
    // first stops the other phone from skipping again on the same
    // votes. The advance picks the next track from the shuffle, which
    // skips turned-off songs. Only a phone that is actually playing
    // advances the track; a paused phone just clears the votes and
    // lets the playing phone move on.
    musicSkipVotes = [];
    musicSkipTrack = null;
    musicUpdateSkipButton();
    await musicWriteSkipVotes([], track);
    if (musicPlaying) musicAdvance();
  }

  // Move to the next track: follow the shared one if the other phone
  // already moved on, otherwise pick the next track ourselves (which
  // shares it). Used by the natural advance paths and mood changes.
  function musicAdvance() {
    if (musicFollowShared()) return;
    var track = musicNextTrack();
    if (track) musicPlayTrack(track);
  }
  function musicPlayTrack(track, startAtSec, isFollow, cut) {
    if (!track) return;
    musicEnsureAudio();
    musicSetAudioSession();
    // The AudioContext must be resumed from a user gesture, or it stays
    // suspended and nothing is heard. Play is that gesture; resuming an
    // already-running context is a no-op. Resume from any non-running
    // state, not just "suspended": after an interruption iOS leaves the
    // context "interrupted", and skipping the resume there leaves the
    // track playing silently even when Play is tapped.
    try {
      if (musicAudioCtx && musicAudioCtx.state !== "running") {
        var rp = musicAudioCtx.resume();
        if (rp && rp.catch) rp.catch(function () {});
      }
    } catch (e) {}
    var next = musicOtherEl();
    var cur = musicActive === "A" ? musicAudioA : musicAudioB;
    next.src = track.file;
    musicSetElVolume(next, 0);
    musicCurrentTitle = track.title || track.file;
    musicUpdateMediaSession();
    musicCurrentGain = (typeof track.gain === "number" && track.gain > 0) ? track.gain : 1;
    musicCurrentFile = track.file;
    musicAdvancing = false;
    if (!isFollow) musicWriteTrackState(track);
    var doPlay = function () {
      var p = next.play();
      if (p && p.catch) p.catch(function () {
        // A rejected play must not leave the button lying: it already
        // flipped to Pause while nothing is heard. Drop back to paused
        // and forget the file, so tapping Play again rejoins the shared
        // track instead of skipping to a different song.
        musicPlaying = false;
        musicCurrentFile = "";
        musicUpdateUI();
      });
      if (cut) {
        // A resume correction, not a track change: the track this
        // phone just started was stale, so cut it at once instead
        // of fading it out over the right one for four seconds.
        musicSetElVolume(next, musicTargetVolume());
        if (cur) { musicSetElVolume(cur, 0); try { cur.pause(); } catch (e) {} }
      } else {
        musicFade(next, musicTargetVolume(), MUSIC_FADE_MS);
        musicFade(cur, 0, MUSIC_FADE_MS);
      }
      musicActive = musicActive === "A" ? "B" : "A";
      musicUpdateUI();
    };
    if (typeof startAtSec === "number" && startAtSec > 0) {
      // Seek to the shared offset once the metadata is in, so this phone
      // joins the song where the other phone already is. Play starts
      // immediately, inside the tap gesture, and the seek follows:
      // gating play on the metadata left iOS playing silently, with the
      // button already flipped to Pause.
      var onMeta = function () {
        next.removeEventListener("loadedmetadata", onMeta);
        if (next.duration && startAtSec < next.duration) {
          try { next.currentTime = startAtSec; } catch (e) {}
        }
      };
      next.addEventListener("loadedmetadata", onMeta);
      if (next.readyState >= 1) onMeta();
    }
    doPlay();
  }
  // Start the next track a little before the current one ends, so the
  // outgoing track fades out while the incoming one fades in and there is
  // no silence gap and no hard cut. The ended event below is the fallback
  // for tracks too short to pre-roll or if the timer is missed.
  function musicMaybeAdvance() {
    if (!musicPlaying || musicAdvancing) return;
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (!el || !el.duration || isNaN(el.duration)) return;
    if (el.duration - el.currentTime <= MUSIC_FADE_MS / 1000 + 0.5) {
      musicAdvancing = true;
      musicAdvance();
    }
  }
  function musicOnTrackEnded(ev) {
    var el = (ev && (ev.target || ev.currentTarget)) || null;
    var activeEl = musicActive === "A" ? musicAudioA : musicAudioB;
    if (el && el !== activeEl) return; // the fading-out element ended; ignore it
    if (!musicPlaying) return;
    musicAdvance();
  }
  // Read the shared row fresh from the server, so a phone that was paused
  // or asleep rejoins the track the other phone is actually on, not the
  // one it last heard about over Realtime (which may have dropped while
  // the phone was paused). Updates the mood and the shared track, and
  // reshuffles the queue if the mood changed.
  async function musicRefreshShared() {
    try {
      var res = await db.from("music_state").select("mood, track, started_at, playing").eq("campaign_id", campaignId()).eq("id", musicMainRowId()).single();
      if (res.error || !res.data) return;
      var mood = res.data.mood;
      if (!MUSIC_TRACKS.hasOwnProperty(mood)) return;
      if (mood !== musicMood) {
        musicMood = mood;
        musicShuffleQueue(mood);
        applyBackground();
      }
      musicSharedTrack = res.data.track || null;
      musicSharedStartedAt = res.data.started_at ? Date.parse(res.data.started_at) : null;
      musicSharedPlaying = (typeof res.data.playing === "boolean") ? res.data.playing : null;
    } catch (e) { /* offline: fall back to the cached shared track */ }
  }
  // Pull a drifting phone back to the shared song: if the other phone
  // moved to a different song, join it; if it is the same song but this
  // phone's position is more than a few seconds off the shared spot,
  // seek to the shared spot; if the other phone paused, pause here too.
  // Runs on the 15s tick and whenever the page comes back into view, so
  // a phone that missed a Realtime update (sleep, background tab) does
  // not sit a whole song behind the other phone. A paused phone only
  // refreshes the shared track below (no pause or play), so its cache
  // is fresh when Play is tapped instead of still naming the track it
  // paused on while the other phone moved on.
  async function musicResyncTick() {
    if (!musicReady || musicAdvancing) return;
    try { await musicRefreshShared(); } catch (e) { return; }
    if (!musicPlaying) return;
    if (musicSharedPlaying === false && musicSharedTrack) { musicPause(); return; }
    if (!musicSharedTrack || !musicSharedStartedAt) return;
    if (musicSharedTrack !== musicCurrentFile) { musicFollowShared(); return; }
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (!el || !el.duration || isNaN(el.duration)) return;
    var offset = (Date.now() - musicSharedStartedAt) / 1000;
    if (offset < 0 || offset >= el.duration) return;
    if (Math.abs(el.currentTime - offset) > 5) {
      try { el.currentTime = offset; } catch (e) {}
    }
  }
  // After a track start, check that this phone is actually making
  // sound (v258). If the phone claims to be playing but the active
  // element is paused, or the AudioContext never got running, the
  // button is lying: drop back to paused honestly so the next Play
  // tap retries cleanly instead of sitting on "Pause" with no sound.
  // Runs once, shortly after the start, so a normal startup (play()
  // still resolving, context still resuming) is not mistaken for a
  // failure. The watchdog keeps retrying a resume in the background;
  // this only corrects the flag when the sound is genuinely absent.
  function musicVerifyAudible() {
    setTimeout(function () {
      if (!musicPlaying) return;
      var el = musicActive === "A" ? musicAudioA : musicAudioB;
      var ctxSilent = !!(musicAudioCtx && musicAudioCtx.state !== "running");
      var elPaused = !el || el.paused;
      if (!elPaused && !ctxSilent) return;
      // One revival attempt first: resume the context and re-play the
      // element, in case the startup was just slow.
      try {
        if (musicAudioCtx && musicAudioCtx.state !== "running") {
          var rp = musicAudioCtx.resume();
          if (rp && rp.catch) rp.catch(function () {});
        }
      } catch (e) {}
      if (el && el.paused) {
        var p = el.play();
        if (p && p.catch) p.catch(function () {});
      }
      setTimeout(function () {
        if (!musicPlaying) return;
        var el2 = musicActive === "A" ? musicAudioA : musicAudioB;
        var stillSilent = !el2 || el2.paused || !!(musicAudioCtx && musicAudioCtx.state !== "running");
        if (stillSilent) {
          musicPlaying = false;
          musicCurrentFile = "";
          musicUpdateUI();
        }
      }, 1200);
    }, 1200);
  }
  async function musicStart() {
    musicSetAudioSession();
    // v234: start the SFX context from this same tap, so effect sounds
    // can play later from a poll. Fire and forget: the resume inside
    // sfxUnlock runs synchronously in this gesture, before any await.
    var sfxP = sfxUnlock();
    if (sfxP && sfxP.catch) sfxP.catch(function () {});
    // Unlock audio synchronously inside this tap (the user gesture)
    // and await the resume, so the AudioContext is actually running
    // before any track starts (v258). A fire-and-forget resume can
    // leave play() running into a still suspended context, which
    // plays silently with the button already flipped to Pause. After
    // an interruption iOS leaves the context "interrupted", not
    // "suspended", so resume from any non-running state. The race
    // caps the wait so a hung resume cannot block the Play tap.
    musicEnsureAudio();
    try {
      if (musicAudioCtx && musicAudioCtx.state !== "running") {
        await Promise.race([
          musicAudioCtx.resume(),
          new Promise(function (res) { setTimeout(res, 700); })
        ]);
      }
    } catch (e) { /* resume failed: the play below may still work, and the verify step drops back honestly if it does not */ }
    // Fresh-read the CURRENT campaign's shared state before choosing
    // any track (v258). The cached values can still describe the
    // previous campaign after a pause + switch (they only update when
    // loadMusicState's read lands), and starting the cached track
    // first rejoins the wrong campaign's song. Read first, then join
    // this campaign's track at its shared position. The context was
    // already resumed in the tap above, so the play() after this
    // fetch still produces sound. A paused phone stays paused on a
    // switch and only plays when Play is tapped; this is that tap.
    try { await musicRefreshShared(); } catch (e) { /* offline: fall back to the cached shared track */ }
    musicPlaying = true;
    musicWritePlaying(true);
    if (musicSharedTrack) {
      if (musicSharedPlaying === false) {
        // Nobody is playing: the shared offset ticked through the pause,
        // so it no longer says where the music actually is. This phone
        // is the driver now: if it is already playing the shared track,
        // reset the shared clock to its actual position; otherwise
        // restart the shared track from the top with a fresh clock.
        var shared = null;
        var sharedList = MUSIC_TRACKS[musicMood] || [];
        for (var si = 0; si < sharedList.length; si++) if (sharedList[si].file === musicSharedTrack) shared = sharedList[si];
        if (shared && !musicIsDisabled(musicSharedTrack)) {
          if (musicCurrentFile === musicSharedTrack) {
            var el = musicActive === "A" ? musicAudioA : musicAudioB;
            var pos = (el && !isNaN(el.currentTime)) ? el.currentTime : 0;
            var at = new Date(Date.now() - pos * 1000).toISOString();
            musicSharedStartedAt = Date.parse(at);
            try { await db.from("music_state").update({ started_at: at, updated_at: at }).eq("campaign_id", campaignId()).eq("id", musicMainRowId()); } catch (e) { /* offline: the clock stays stale until the next write */ }
          } else {
            musicPlayTrack(shared, 0, false, true);
          }
          musicUpdateUI();
          musicVerifyAudible();
          return;
        }
        // Shared track turned off here: fall through to pick this
        // phone's own next track below.
      } else if (musicFollowShared(true)) {
        musicUpdateUI();
        musicVerifyAudible();
        return;
      }
    }
    var track = musicNextTrack();
    if (!track) {
      musicPlaying = false;
      musicUpdateUI();
      return;
    }
    musicPlayTrack(track);
    musicVerifyAudible();
  }
  function musicPause() {
    musicPlaying = false;
    musicWritePlaying(false);
    // Forget which file this phone was on, so tapping Play again rejoins
    // the shared track where the other phone is, instead of starting a
    // different track. Pause is per-phone: the other phone keeps playing.
    musicCurrentFile = "";
    if (musicAudioA) musicAudioA.pause();
    if (musicAudioB) musicAudioB.pause();
    musicUpdateUI();
  }
  function musicToggle() {
    if (musicPlaying) musicPause();
    else musicStart();
  }
  function musicSetVolume(v) {
    musicVolume = Math.max(0, Math.min(1, v));
    try { localStorage.setItem("hub-music-volume", String(musicVolume)); } catch (e) { /* ignore */ }
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (el) musicSetElVolume(el, musicTargetVolume());
    musicUpdateUI();
  }
  async function loadMusicState(forceFollow) {
    var res = await db.from("music_state").select("mood, track, started_at, playing").eq("campaign_id", campaignId()).eq("id", musicMainRowId()).single();
    if (res.error || !res.data) {
      // No row for this campaign yet (a new campaign has none): create
      // it with the Opening mood, so the shared mood has somewhere to
      // live. The id is a per-campaign integer (see campaignIntId).
      var ins = await db.from("music_state").insert({ id: musicMainRowId(), campaign_id: campaignId(), mood: "opening", track: null, started_at: null, started_by: null, playing: false, updated_at: new Date().toISOString() }).select("mood, track, started_at, playing").single();
      if (ins.error || !ins.data) return; // table not there yet (SQL not run): local mood only
      res = ins;
    }
    var mood = res.data.mood;
    if (!MUSIC_TRACKS.hasOwnProperty(mood)) return;
    var changed = mood !== musicMood;
    musicMood = mood;
    musicReady = true;
    // Remember the shared track so Play and advances can follow it.
    musicSharedTrack = res.data.track || null;
    musicSharedStartedAt = res.data.started_at ? Date.parse(res.data.started_at) : null;
    musicSharedPlaying = (typeof res.data.playing === "boolean") ? res.data.playing : null;
    if (musicPlaying) {
      // The other phone paused: pause here too, so pause syncs. A fresh
      // row (no shared track yet) is not a pause, it is a campaign with
      // no music yet, so it falls through to start one.
      if (musicSharedPlaying === false && musicSharedTrack) {
        musicPause();
      } else {
        if (changed) musicShuffleQueue(musicMood);
        if (forceFollow) {
          // Nathan's switch rule: switching campaigns while music is
          // playing treats it like a pause and resyncs to wherever the
          // music is playing in that campaign. Join the shared track
          // at its offset even when it is the same file (re-seek) and
          // even when the offset is old. If that cannot join, fall
          // through to the normal advance below.
          if (!musicForceFollowShared()) musicAdvance();
        } else if (changed) {
          musicAdvance();
        } else {
          // Same mood, but the other phone moved to a new track: follow it.
          musicFollowShared();
        }
      }
    }
    musicUpdateUI();
    musicLoadSkipVotes();
    applyBackground();
  }
  async function setMusicMood(mood) {
    if (!MUSIC_TRACKS.hasOwnProperty(mood)) return;
    var changed = mood !== musicMood;
    musicMood = mood;
    applyBackground();
    if (changed) musicShuffleQueue(mood);
    musicUpdateUI();
    if (musicReady) {
      await db.from("music_state").update({ mood: mood, updated_at: new Date().toISOString() }).eq("campaign_id", campaignId()).eq("id", musicMainRowId());
    }
    if (changed && musicPlaying) {
      musicAdvance();
    }
  }
  // Auto means "follow the live state right now": a fight forces
  // combat; otherwise go back to the mood from before the last fight,
  // or the DM's manual pick if one is set, or opening as the last
  // fallback. (v228: Auto re-derives the mood on tap instead of just
  // clearing the pick and waiting for the next automatic change,
  // which left a stuck combat mood stuck.)
  function deriveAutoMood() {
    if (typeof battleActive !== "undefined" && battleActive) return "combat";
    if (musicPreCombatMood) return musicPreCombatMood;
    if (musicMoodManual) return musicMoodManual;
    return "opening";
  }
  // DM mode selector in the music pop-out: pick a mood by hand, or
  // Auto to hand control back to the automatic logic. A picked mood
  // switches the shared mood now, so both phones hear it. Auto clears
  // the pick and re-derives the mood from the live state right now
  // (fight -> combat, else the mood from before the last fight, else
  // opening), so a mood stuck on combat does not stay stuck.
  function musicSetManualMood(value) {
    if (value === "auto") {
      // v229: clear the pick BEFORE deriving, or deriveAutoMood sees
      // the old manual pick and returns it (a hand-picked "combat"
      // made Auto a no-op and the mood stayed stuck on combat).
      musicMoodManual = null;
      try { localStorage.removeItem("hub-music-manual-mood"); } catch (e) {}
      var target = deriveAutoMood();
      setMusicMood(target);
      return;
    }
    if (!MUSIC_TRACKS.hasOwnProperty(value)) return;
    musicMoodManual = value;
    try { localStorage.setItem("hub-music-manual-mood", value); } catch (e) {}
    setMusicMood(value);
  }
  // If the song title in the music panel is too long to fit, scroll
  // it across so the whole name is visible. The shift is how far the
  // text has to travel, and the duration keeps the scroll speed
  // readable. Runs after layout, so a just-opened panel reports
  // real widths. When the panel is hidden the widths are zero and
  // nothing scrolls; opening the panel runs musicUpdateUI again.
  function musicTitleMarquee() {
    var title = document.querySelector(".music-panel-title");
    var text = title ? title.querySelector("[data-music-title]") : null;
    if (!title || !text) return;
    requestAnimationFrame(function () {
      title.classList.remove("scrolling");
      var overflow = text.offsetWidth - title.clientWidth;
      if (overflow > 4) {
        title.style.setProperty("--marquee-shift", (-overflow) + "px");
        title.style.setProperty("--marquee-duration", ((overflow / 60) + 3).toFixed(2) + "s");
        void title.offsetWidth;
        title.classList.add("scrolling");
      }
    });
  }
  function musicUpdateUI() {
    var label = musicMoodLabel(musicMood);
    var tracks = MUSIC_TRACKS[musicMood] || [];
    var status = tracks.length ? (musicPlaying ? ("Now playing: " + musicCurrentTitle) : ("Paused: " + (musicCurrentTitle || label))) : "No tracks yet for " + label + ". Nathan will add MP3s.";
    try {
      if ("mediaSession" in navigator) {
        navigator.mediaSession.playbackState = musicPlaying ? "playing" : "paused";
      }
    } catch (e) { /* ignore */ }
    document.querySelectorAll("[data-music-mood-label]").forEach(function (el) { el.textContent = label; });
    document.querySelectorAll("[data-music-title]").forEach(function (el) { el.textContent = musicCurrentTitle || label; });
    document.querySelectorAll("[data-music-status]").forEach(function (el) { el.textContent = status; });
    document.querySelectorAll("[data-music-play-label]").forEach(function (el) { el.textContent = musicPlaying ? "Pause" : "Play"; });
    document.querySelectorAll("[data-music-volume]").forEach(function (el) { el.value = Math.round(musicVolume * 100); });
    document.querySelectorAll("[data-music-mood-btn]").forEach(function (btn) {
      btn.classList.toggle("active", btn.dataset.musicMoodBtn === musicMood);
    });
    document.querySelectorAll("[data-music-mode-select]").forEach(function (sel) { sel.value = musicMoodManual || "auto"; });
    musicTitleMarquee();
  }
  function renderMusicTab() {
    var list = $("music-mood-list");
    if (list) {
      list.innerHTML = MUSIC_MOODS.map(function (m) {
        var tracks = MUSIC_TRACKS[m.id] || [];
        var trackHtml = tracks.length
          ? '<ul class="music-tracks">' + tracks.map(function (t) {
              var off = musicIsDisabled(t.file);
              return '<li class="' + (off ? 'music-track-off' : '') + '"><span>' + escapeHtml(t.title || t.file) + '</span>' +
                '<button type="button" class="music-track-toggle" data-mode="interact" data-music-track-toggle="' + escapeHtml(t.file) + '" aria-pressed="' + (off ? 'false' : 'true') + '">' + (off ? 'Off' : 'On') + '</button></li>';
            }).join("") + '</ul>'
          : '<p class="empty">No tracks yet. Nathan will add MP3s for this mood.</p>';
        return '<div class="card"><p class="title">' + escapeHtml(m.label) + '</p>' +
          '<p class="meta">' + escapeHtml(m.desc) + '</p>' +
          '<button type="button" class="mood-btn" data-mode="interact" data-music-mood-btn="' + m.id + '">Play ' + escapeHtml(m.label) + '</button>' +
          trackHtml + '</div>';
      }).join("");
      list.querySelectorAll("[data-music-mood-btn]").forEach(function (btn) {
        btn.addEventListener("click", function () { setMusicMood(btn.dataset.musicMoodBtn); });
      });
      list.querySelectorAll("[data-music-track-toggle]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var file = btn.dataset.musicTrackToggle;
          var off = !musicIsDisabled(file);
          musicSetDisabled(file, off);
          if (off && musicPlaying && musicCurrentFile === file) musicAdvance();
          renderMusicTab();
        });
      });
    }
    musicUpdateUI();
  }


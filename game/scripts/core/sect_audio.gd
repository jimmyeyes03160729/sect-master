extends Node
## Lightweight, separately saved audio preferences. Web starts on player interaction.

const TRACKS := {
	"title": "res://assets/audio/title.ogg",
	"sect": "res://assets/audio/sect.ogg",
	"duel": "res://assets/audio/duel.wav",
}
const CUES := {
	"click": "res://assets/audio/click.wav",
	"seal": "res://assets/audio/seal.wav",
	"slash": "res://assets/audio/slash.wav",
	"hit": "res://assets/audio/hit.wav",
	"lightning": "res://assets/audio/lightning.wav",
	"shield": "res://assets/audio/shield.wav",
}
const PREFS := "user://sect_audio_settings.cfg"
var _music_enabled := true
var _sfx_enabled := true
var _unlocked := not OS.has_feature("web")
var _want := ""
var _current := ""
var _bgm: AudioStreamPlayer
var _fx: Array[AudioStreamPlayer] = []
var _fx_index := 0
var _last_cue: Dictionary = {}
var _saved_position: Dictionary = {}

func _ready() -> void:
	var prefs := ConfigFile.new()
	if prefs.load(PREFS) == OK:
		_music_enabled = bool(prefs.get_value("audio", "music", true))
		_sfx_enabled = bool(prefs.get_value("audio", "effects", true))
	_bgm = AudioStreamPlayer.new()
	_bgm.volume_db = -22.0
	add_child(_bgm)
	for i in range(3):
		var channel := AudioStreamPlayer.new()
		_fx.append(channel)
		add_child(channel)

func _exit_tree() -> void:
	if is_instance_valid(_bgm):
		_bgm.stop()
		_bgm.stream = null
	for channel in _fx:
		if is_instance_valid(channel):
			channel.stop()
			channel.stream = null

func _notification(what: int) -> void:
	if not is_instance_valid(_bgm):
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_bgm.stream_paused = true
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_bgm.stream_paused = false

func unlock_audio() -> void:
	if _unlocked:
		return
	_unlocked = true
	_refresh()

func play_music(track: String) -> void:
	if not TRACKS.has(track):
		return
	_want = track
	_refresh()

func _refresh() -> void:
	if not is_instance_valid(_bgm) or not _unlocked:
		return
	if not _music_enabled:
		_remember_position()
		_bgm.stop()
		return
	if _want == "" or (_current == _want and _bgm.playing):
		return
	_remember_position()
	var stream := load(String(TRACKS[_want])) as AudioStream
	if stream == null:
		return
	_bgm.stop()
	if stream is AudioStreamOggVorbis:
		stream.loop = true
	elif stream is AudioStreamMP3:
		stream.loop = true
	elif stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	_bgm.stream = stream
	_current = _want
	_bgm.volume_db = -24.0 if _current == "duel" else -22.0
	_bgm.play(float(_saved_position.get(_current, 0.0)))

func _remember_position() -> void:
	if _current != "" and _bgm.playing and _current != "duel":
		_saved_position[_current] = _bgm.get_playback_position()

func play_sfx(cue: String) -> void:
	if not _unlocked or not _sfx_enabled or not CUES.has(cue):
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_cue.get(cue, -1000)) < 100:
		return
	_last_cue[cue] = now
	var stream := load(String(CUES[cue])) as AudioStream
	if stream == null:
		return
	var channel := _fx[_fx_index]
	_fx_index = (_fx_index + 1) % _fx.size()
	channel.stream = stream
	channel.volume_db = -19.0 if cue == "lightning" else -17.0
	channel.play()

func get_music_enabled() -> bool:
	return _music_enabled

func get_sfx_enabled() -> bool:
	return _sfx_enabled

func set_music_enabled(enabled: bool) -> void:
	_music_enabled = enabled
	_refresh()
	_save()

func set_sfx_enabled(enabled: bool) -> void:
	_sfx_enabled = enabled
	if not enabled:
		for channel in _fx:
			channel.stop()
	_save()

func _save() -> void:
	var prefs := ConfigFile.new()
	prefs.set_value("audio", "music", _music_enabled)
	prefs.set_value("audio", "effects", _sfx_enabled)
	prefs.save(PREFS)

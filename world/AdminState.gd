extends Node
class_name AdminState
## Server-side admin state shared by every player (group "admin_state"; node "AdminState" in main.tscn).
## Today it holds one switch: the phone map is disabled for everybody (map_disabled). Section 5 (time / weather admin)
## reuses the same permission check, so the rules live here once.
##
## How it works
##  - The server (or the host, or a single-player game) is the only authority. The state lives there and is saved to
##    user://server_state.cfg, so it survives a restart of the server.
##  - Offline / single player: the local player is the admin, changes apply immediately.
##  - Online: an admin client sends a REQUEST (rpc to the server). The server checks the sender's id with is_admin(),
##    and only then changes the state and broadcasts it to every peer. A normal player's request is ignored.
##  - New players: when a peer connects the server pushes the current state to it; the client also asks once when it
##    connects (whichever arrives first wins, both carry the same value), so nobody sees a stale map.
##  - Who is an admin: the server / host always. Others only through grant_admin(peer_id), which only works on the
##    server (hook it to your own login / admin-list code). Clients learn their own admin flag from the server, which
##    is used only to show or hide the switch in the UI; the real check is always done again on the server.
## Everything that must react (the phone) listens to map_disabled_changed; nothing polls.

signal map_disabled_changed(disabled: bool)
signal npcs_disabled_changed(disabled: bool)
signal admin_changed(admin: bool)

const SAVE_PATH: String = "user://server_state.cfg"

## True = the phone map is off for all players.
var map_disabled: bool = false
## True = every NPC (citizens + traffic cars) is stopped and removed from the world for ALL players in the room.
var npcs_disabled: bool = false

var _admin_peers: Dictionary = {} # server only: peer id -> true (the server itself, id 1, is always an admin)
var _local_admin: bool = false    # client only: what the server told us about ourselves


func _ready() -> void:
	add_to_group("admin_state")
	process_mode = Node.PROCESS_MODE_ALWAYS
	if is_server_side():
		_load()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	# joined a running game before this node existed (scene loaded late): ask the server for the current state
	if _online() and not multiplayer.is_server():
		_request_sync()


# ------------------------------------------------------------------ who is who
## True when a real network session is running (an OfflineMultiplayerPeer counts as "offline").
func _online() -> bool:
	if not multiplayer.has_multiplayer_peer():
		return false
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## True on the machine that owns the state: a single-player game, or the server / host of a session.
func is_server_side() -> bool:
	return not _online() or multiplayer.is_server()


## Admin check. Without an argument: is THIS device an admin (used by the UI). With a peer id: the server's
## decision about that peer (used when a request arrives).
func is_admin(peer_id: int = -1) -> bool:
	if not _online():
		return true # single player: you are the owner of the game
	if multiplayer.is_server():
		var id: int = multiplayer.get_unique_id() if peer_id < 0 else peer_id
		return id == 1 or _admin_peers.has(id)
	# a client can only know about itself, and only as a hint for the UI
	if peer_id < 0 or peer_id == multiplayer.get_unique_id():
		return _local_admin
	return false


## Server only: make a connected player an admin (or take it away).
func grant_admin(peer_id: int, value: bool = true) -> void:
	if not (_online() and multiplayer.is_server()):
		return
	if value:
		_admin_peers[peer_id] = true
	else:
		_admin_peers.erase(peer_id)
	if peer_id != 1 and multiplayer.get_peers().has(peer_id):
		_rpc_sync_admin.rpc_id(peer_id, value)


# ------------------------------------------------------------------ the map switch
## Called by the UI. Safe for anybody to call: a non-admin call does nothing (and the server re-checks anyway).
func set_map_disabled(value: bool) -> void:
	if not is_admin():
		return
	if not _online():
		_server_set_map_disabled(value) # single player
	elif multiplayer.is_server():
		_server_set_map_disabled(value)
	else:
		_rpc_request_map_disabled.rpc_id(1, value)


## Client -> server. any_peer so an admin client may ask; the server decides who is allowed.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_map_disabled(value: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not is_admin(sender):
		push_warning("AdminState: peer %d tried to change the map without permission" % sender)
		return
	_server_set_map_disabled(value)


## ---- the NPC switch (same rules as the map switch: server decides, everybody gets it) ----
func set_npcs_disabled(value: bool) -> void:
	if not is_admin():
		return
	if not _online() or multiplayer.is_server():
		_server_set_npcs_disabled(value)
	else:
		_rpc_request_npcs_disabled.rpc_id(1, value)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_npcs_disabled(value: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not is_admin(sender):
		push_warning("AdminState: peer %d tried to switch the NPCs without permission" % sender)
		return
	_server_set_npcs_disabled(value)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_npcs_disabled(value: bool) -> void:
	_apply_npcs_disabled(value)


func _server_set_npcs_disabled(value: bool) -> void:
	_apply_npcs_disabled(value)
	_save()
	if _online():
		_rpc_sync_npcs_disabled.rpc(value)


func _apply_npcs_disabled(value: bool) -> void:
	if npcs_disabled == value:
		return
	npcs_disabled = value
	npcs_disabled_changed.emit(value)


## Client -> server: "send me the current state" (new player). Answered only to the asking peer.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_sync() -> void:
	if not multiplayer.is_server():
		return
	_push_state_to(multiplayer.get_remote_sender_id())


## Server -> clients. "authority" = only the server may send it, so one client cannot fake it to another.
@rpc("authority", "call_remote", "reliable")
func _rpc_sync_map_disabled(value: bool) -> void:
	_apply_map_disabled(value)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_admin(value: bool) -> void:
	if _local_admin != value:
		_local_admin = value
		admin_changed.emit(is_admin())


func _server_set_map_disabled(value: bool) -> void:
	_apply_map_disabled(value)
	_save()
	if _online():
		_rpc_sync_map_disabled.rpc(value) # every connected peer


func _apply_map_disabled(value: bool) -> void:
	if map_disabled == value:
		return
	map_disabled = value
	map_disabled_changed.emit(value)


# ------------------------------------------------------------------ joining / leaving
func _push_state_to(peer_id: int) -> void:
	if peer_id <= 0 or not multiplayer.get_peers().has(peer_id):
		return
	_rpc_sync_map_disabled.rpc_id(peer_id, map_disabled)
	_rpc_sync_npcs_disabled.rpc_id(peer_id, npcs_disabled)
	_rpc_sync_admin.rpc_id(peer_id, is_admin(peer_id))


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_push_state_to(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	_admin_peers.erase(peer_id)


func _on_connected_to_server() -> void:
	_request_sync()


func _request_sync() -> void:
	_rpc_request_sync.rpc_id(1)


## Lost the server: go back to the local (single player) state.
func _on_server_disconnected() -> void:
	_local_admin = false
	_load()
	admin_changed.emit(is_admin())


# ------------------------------------------------------------------ saving (server / single player only)
func _save() -> void:
	if not is_server_side():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("server", "map_disabled", map_disabled)
	cfg.set_value("server", "npcs_disabled", npcs_disabled)
	var err: int = cfg.save(SAVE_PATH)
	if err != OK:
		push_warning("AdminState: could not save %s (error %d)" % [SAVE_PATH, err])


func _load() -> void:
	var cfg := ConfigFile.new()
	var value: bool = false
	var npc_value: bool = false
	if cfg.load(SAVE_PATH) == OK:
		value = bool(cfg.get_value("server", "map_disabled", false))
		npc_value = bool(cfg.get_value("server", "npcs_disabled", false))
	_apply_map_disabled(value)
	_apply_npcs_disabled(npc_value)

extends RefCounted
## Money for killing an NPC (citizen or the driver of a traffic car): Wallet.NPC_KILL_REWARD (10 ﷼).
## Runs only where the NPC is simulated (host / offline). `peer` = the player who caused the kill (offline / the host = 1).
## LanNet.pay_npc_kill pays a guest over the network; offline it falls back to the local wallet.

const Wallet = preload("res://ui/Wallet.gd")


static func pay(node: Node, peer: int, head: bool = false) -> void:
	if peer <= 0 or node == null or not node.is_inside_tree():
		return
	var lan := node.get_tree().get_first_node_in_group("lan_net")
	if lan != null and lan.has_method("pay_npc_kill"):
		lan.call("pay_npc_kill", peer, head)
	else:
		Wallet.add(Wallet.NPC_HEADSHOT_REWARD if head else Wallet.NPC_KILL_REWARD, "npc")

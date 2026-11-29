extends Screen
## A shop counter: buy anything on the shop's list, sorted into tabs (hull,
## deck and cabin, motors, fittings, fishing) when it sells more than one
## kind of thing. Boat blocks go into the inventory, ready for the workshop.

const GROUPS := ["Hull", "Deck & cabin", "Motors", "Fittings", "Fishing", "Other"]

var shop: ShopDef
var _groups: Array = []  # the group names that have stock, in order


func _init(p_shop: ShopDef) -> void:
	shop = p_shop
	title = shop.display_name
	subtitle = shop.greeting
	for g in GROUPS:
		if shop.stock.any(func(id): return group_of(id) == g):
			_groups.append(g)
	if _groups.size() > 1:
		tabs = PackedStringArray(_groups)


## Which tab a stock item belongs in.
static func group_of(id: StringName) -> String:
	var block := BlockLibrary.get_block(id)
	if block:
		match block.category:
			BlockDef.Category.STRUCTURE:
				return "Hull" if block.buoyant else "Deck & cabin"
			BlockDef.Category.PROPULSION:
				return "Motors"
			BlockDef.Category.DECORATION:
				return "Deck & cabin"
		return "Fittings"
	var item := ItemLibrary.get_item(id)
	if item and item.category in [ItemDef.Category.BAIT, ItemDef.Category.TOOL]:
		return "Fishing"
	return "Other"


func _fill() -> void:
	var group: String = _groups[current_tab] if tabs.size() > 1 else ""
	for id in shop.stock:
		if group != "" and group_of(id) != group:
			continue
		var price := shop.price_of(id)
		var have := Inventory.count(id)
		var buttons: Array = [["Buy  $%d" % price, buy.bind(id, 1), Economy.can_afford(price)]]
		if price * 10 <= 200:
			buttons.append(["10 for $%d" % (price * 10), buy.bind(id, 10), Economy.can_afford(price * 10)])
		add_row(ItemLibrary.name_of(id), _description(id), buttons, "You have %d" % have if have > 0 else "")


## Returns true if the purchase went through.
func buy(id: StringName, count: int) -> bool:
	var cost := shop.price_of(id) * count
	if not Economy.spend(cost, "Bought %d %s" % [count, ItemLibrary.name_of(id)]):
		EventBus.notify.emit("You can't afford that.")
		return false
	Inventory.add(id, count)
	return true


func _description(id: StringName) -> String:
	var item := ItemLibrary.get_item(id)
	if item:
		return item.description
	var block := BlockLibrary.get_block(id)
	return block.description if block else ""

-- RpgToolProxy.lua
-- A dropped tool lies on the ground as a vanilla LootHarvestable, which cannot draw a
-- tool: it asks the global GetToolProxyItem( toolUuid ) for a stand-in part and draws
-- that. Vanilla's list of stand-ins is private, so our tools had none and lay there
-- invisible. This wraps GetToolProxyItem to add ours (stand-in parts in
-- Objects/Database/ShapeSets/rpg_tool_parts.shapeset).
--
-- util.lua defines GetToolProxyItem and is loaded again by many scripts, which replaces
-- it, so ensure() runs every frame, and the loot script's own update re-checks just
-- before it asks.

RpgToolProxy = RpgToolProxy or {}

local TAG = "[RPG]"
RpgToolProxy.VERSION = 1

-- tool uuid -> stand-in part uuid (strings)
RpgToolProxy.PROXIES = {
	[RpgConfig.THROW_HAMMER.uuid] = "38cf449e-15cc-4319-90d4-2e5a19e33e06",
	[RpgConfig.PIKE.uuid] = "d29f556a-97ab-41ad-a0d2-e114e8aedbe5",
	[RpgConfig.NET_LAUNCHER.uuid] = RpgConfig.NET_LAUNCHER.proxyUuid,
	[RpgConfig.BEARING_SMG.uuid] = RpgConfig.BEARING_SMG.proxyUuid,
}

function RpgToolProxy.lookup( toolUuid )
	local proxy = RpgToolProxy.PROXIES[tostring( toolUuid )]
	return proxy and sm.uuid.new( proxy ) or nil
end

function RpgToolProxy.hookLookup()
	if type( GetToolProxyItem ) ~= "function" or GetToolProxyItem == RpgToolProxy.lookupHook then
		return false
	end
	local original = GetToolProxyItem
	local hook = function( toolUuid )
		local ours = RpgToolProxy.lookup( toolUuid )
		if ours then
			return ours
		end
		return original( toolUuid )
	end
	RpgToolProxy.lookupHook = hook
	GetToolProxyItem = hook
	return true
end

function RpgToolProxy.hookLoot()
	local cls = LootHarvestable
	if type( cls ) ~= "table" or type( cls.client_onClientDataUpdate ) ~= "function" then
		return false
	end
	local original = cls.client_onClientDataUpdate
	if original == cls.rpg_proxyHook then
		if cls.rpg_proxyVersion == RpgToolProxy.VERSION then
			return false
		end
		original = cls.rpg_proxyOriginal
	end
	local hook = function( self, ... )
		RpgToolProxy.hookLookup()
		return original( self, ... )
	end
	cls.rpg_proxyOriginal = original
	cls.rpg_proxyHook = hook
	cls.rpg_proxyVersion = RpgToolProxy.VERSION
	cls.client_onClientDataUpdate = hook
	print( TAG, "tool proxy: wrapped LootHarvestable.client_onClientDataUpdate" )
	return true
end

function RpgToolProxy.ensure()
	RpgToolProxy.hookLookup()
	RpgToolProxy.hookLoot()
end

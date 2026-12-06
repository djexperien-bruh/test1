-- Expanimator Studio — ValueCodec
-- Converts Roblox value types to plain, JSON-safe tagged tables and back.
-- Used by project saves, undo snapshots, clipboard payloads and cutscene data.

local ValueCodec = {}

local MAX_DEPTH = 48

local function encode(value: any, depth: number): any
	if depth > MAX_DEPTH then
		return nil
	end
	local ty = typeof(value)
	if ty == "nil" then
		return nil
	elseif ty == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return { t = "N", v = 0 }
		end
		return { t = "N", v = value }
	elseif ty == "boolean" then
		return { t = "B", v = value }
	elseif ty == "string" then
		return { t = "S", v = value }
	elseif ty == "CFrame" then
		local p = value.Position
		local x, y, z, m11, m12, m13, m21, m22, m23, m31, m32, m33 = value:GetComponents()
		return {
			t = "CF",
			p = { p.X, p.Y, p.Z },
			r = { m11, m12, m13, m21, m22, m23, m31, m32, m33 },
		}
	elseif ty == "Vector3" then
		return { t = "V3", v = { value.X, value.Y, value.Z } }
	elseif ty == "Vector2" then
		return { t = "V2", v = { value.X, value.Y } }
	elseif ty == "Color3" then
		return { t = "C3", v = { value.R, value.G, value.B } }
	elseif ty == "UDim2" then
		return {
			t = "U2",
			v = {
				value.X.Scale, value.X.Offset,
				value.Y.Scale, value.Y.Offset,
			},
		}
	elseif ty == "UDim" then
		return { t = "U1", v = { value.Scale, value.Offset } }
	elseif ty == "EnumItem" then
		return { t = "E", e = tostring(value.EnumType), n = value.Name }
	elseif ty == "table" then
		local entries = {}
		for k, v in pairs(value) do
			local ek = encode(k, depth + 1)
			local ev = encode(v, depth + 1)
			if ek ~= nil and ev ~= nil then
				table.insert(entries, { k = ek, v = ev })
			end
		end
		return { t = "T", v = entries }
	elseif ty == "Instance" then
		-- Instances are intentionally never serialized. Callers store paths.
		return nil
	end
	return nil
end

local function decode(value: any, depth: number): any
	if type(value) ~= "table" or type(value.t) ~= "string" then
		return value
	end
	if depth > MAX_DEPTH then
		return nil
	end
	local tag = value.t
	if tag == "CF" then
		local p, r = value.p, value.r
		if type(p) ~= "table" or type(r) ~= "table" or #p < 3 or #r < 9 then
			return CFrame.identity
		end
		return CFrame.new(p[1], p[2], p[3], r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9])
	elseif tag == "V3" then
		local v = value.v or {}
		return Vector3.new(v[1] or 0, v[2] or 0, v[3] or 0)
	elseif tag == "V2" then
		local v = value.v or {}
		return Vector2.new(v[1] or 0, v[2] or 0)
	elseif tag == "C3" then
		local v = value.v or {}
		return Color3.new(v[1] or 0, v[2] or 0, v[3] or 0)
	elseif tag == "U2" then
		local v = value.v or {}
		return UDim2.new(v[1] or 0, v[2] or 0, v[3] or 0, v[4] or 0)
	elseif tag == "U1" then
		local v = value.v or {}
		return UDim.new(v[1] or 0, v[2] or 0)
	elseif tag == "E" then
		local ok, enum = pcall(function()
			return (Enum :: any)[tostring(value.e)]
		end)
		if ok and enum then
			local ok2, item = pcall(function()
				return enum[tostring(value.n)]
			end)
			if ok2 then
				return item
			end
		end
		return nil
	elseif tag == "N" then
		return tonumber(value.v) or 0
	elseif tag == "B" then
		return value.v == true
	elseif tag == "S" then
		return tostring(value.v or "")
	elseif tag == "T" then
		local out = {}
		for _, pair in ipairs(value.v or {}) do
			local k = decode(pair.k, depth + 1)
			local v = decode(pair.v, depth + 1)
			if k ~= nil and v ~= nil then
				out[k] = v
			end
		end
		return out
	end
	return value
end

function ValueCodec.Encode(value: any): any
	return encode(value, 0)
end

function ValueCodec.Decode(value: any): any
	return decode(value, 0)
end

-- Aliases used by older project files and external tools.
ValueCodec.Serialize = ValueCodec.Encode
ValueCodec.Deserialize = ValueCodec.Decode

function ValueCodec.EncodeMap(map: { [any]: any }?): { [any]: any }
	local out = {}
	if map then
		for k, v in pairs(map) do
			out[k] = ValueCodec.Encode(v)
		end
	end
	return out
end

function ValueCodec.DecodeMap(map: { [any]: any }?): { [any]: any }
	local out = {}
	if map then
		for k, v in pairs(map) do
			out[k] = ValueCodec.Decode(v)
		end
	end
	return out
end

return ValueCodec

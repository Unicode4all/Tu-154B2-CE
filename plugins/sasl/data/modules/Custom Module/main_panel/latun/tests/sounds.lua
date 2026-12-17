local sim = dofile("plugins/sasl/data/modules/Custom Module/main_panel/latun/tests/sasl.lua")
local calls,gains={},{}
local function prop(k)
    if k:find("tu154b2/custom/latun/",1,true) then assert(sim.values[k]~=nil,k) end
    return k
end
local m={atan2=math.atan,pow=function(a,b) return a^b end}
setmetatable(m,{__index=math})
local env={moduleDirectory="plugins/sasl/data/modules",globalPropertyi=prop,globalPropertyf=prop,
  get=function(p) return sim.values[p] or 0 end,
  loadSample=function(path)
    local f=assert(io.open(path,"rb"))
    assert(f:read(4)=="RIFF" and f:seek("end")>100)
    f:close()
    return path:match("([^/]+).wav$")
  end,
  math=m,ipairs=ipairs,
  setSampleGain=function(s,g) assert(g>0 and g<=1000) gains[s]=g end,
  playSample=function(s,loop) assert(gains[s] and not loop) calls[#calls+1]=s end}
assert(loadfile("plugins/sasl/data/modules/Custom Module/sounds/left_panel_sounds.lua","t",env))()
local head = "sim/graphics/view/pilots_head_"
local function listen(x,y,z,psi,the,phi)
  sim.values[head.."x"],sim.values[head.."y"],sim.values[head.."z"]=x,y,z
  sim.values[head.."psi"],sim.values[head.."the"],sim.values[head.."phi"]=psi,the,phi
end
listen(-.55,.4,-22.38,0,0,0)
local function step(dt,expected)
  sim.update(dt)
  env.update()
  local s=expected and (expected.."_L,"..expected.."_R") or ""
  assert(table.concat(calls,",")==s,table.concat(calls,",").." expected "..s)
  calls={}
end
step(.02)
sim.press("toggle_distress")
step(.02)
sim.press("toggle_power")
step(.02,"metal_switch")
assert(gains.metal_switch_L>gains.metal_switch_R)
sim.press("toggle_guard")
step(.05,"cap")
step(.2)
sim.press("toggle_distress")
step(.12,"metal_switch_small")
sim.press("toggle_guard")
step(.05,"metal_switch_small")
step(.06)
step(.25,"cap")
sim.press("code_down")
step(.01)
for i=2,12 do sim.press("code_up") step(.02,"plastic_gal") end
sim.press("code_up")
step(.02)
sim.press("code_down")
step(.02,"plastic_gal")
sim.press("voltage_up")
step(.02,"rot_click")
sim.press("voltage_down")
step(.02,"rot_click")
step(.02)
local function selector(x,y,z,psi,the,phi)
  listen(x,y,z,psi,the,phi)
  sim.press(sim.get(sim.base.."controls/code")==12 and "code_down" or "code_up")
  step(.02,"plastic_gal")
  return gains.plastic_gal_L,gains.plastic_gal_R
end
-- Aircraft-space selector pivot, including the attachment offset.
local x,y,z=-1.01450,-.19869,-22.511506
local l,r=selector(x+.5,y,z,0,0,0)
assert(l>r and math.abs(l-400)<.01)
local a,b=selector(x-.5,y,z,0,0,0)
assert(math.abs(a-r)<.01 and math.abs(b-l)<.01)
a,b=selector(x+.5,y,z,270,0,0)
assert(math.abs(a-b)<.01)
a,b=selector(x+.5,y,z,180,0,0)
assert(b>a)
a,b=selector(x,y+1,z,0,-90,0)
assert(math.abs(a-200)<.01 and math.abs(b-200)<.01)
-- Observed X-Plane cockpit view facing the panel.
a,b=selector(-.7954046,.20328684,-22.320944,307.33798,-48.399952,-.3776048)
assert(math.abs(a-b)<.05*math.max(a,b) and a>380 and b>380)
print("Latun stereo triggers passed")


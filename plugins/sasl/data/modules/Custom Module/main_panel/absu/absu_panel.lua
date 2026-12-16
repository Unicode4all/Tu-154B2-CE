-- this is ABSU panel script
-- createGlobalPropertyf("tu154b2/custom/controlls/absu_debug1", 0)
-- absu_debug1 = globalPropertyf("tu154b2/custom/controlls/absu_debug1") 

frame_time = globalPropertyf("tu154b2/custom/time/frame_time") -- time of frame

-- gauges
absu_roll_mode = globalPropertyi("tu154b2/custom/gauges/console/absu_roll_mode") -- режим работы АБСУ. 0 - выкл, 1 - штурвальный, 2 - стаб
absu_pitch_mode = globalPropertyi("tu154b2/custom/gauges/console/absu_pitch_mode") -- режим работы АБСУ. 0 - выкл, 1 - штурвальный, 2 - стаб

-- controls
absu_zpu_sel = globalPropertyi("tu154b2/custom/switchers/console/absu_zpu_sel") -- переключатель ЗПУ. лев - прав
absu_nav_on = globalPropertyi("tu154b2/custom/switchers/console/absu_nav_on") -- стрелки навигация
absu_landing_on = globalPropertyi("tu154b2/custom/switchers/console/absu_landing_on") -- стрелки посадка
absu_needles_on = globalPropertyi("tu154b2/custom/switchers/console/absu_needles_on") -- стрелки
absu_speed_mode = globalPropertyi("tu154b2/custom/switchers/console/absu_speed_mode") -- режим СТУ. 0 - откл, 1 - нву, 2 - аз1, 3 - аз2, 4 - пос
absu_speed_change = globalPropertyi("tu154b2/custom/switchers/console/absu_speed_change") -- ручка изменения скорости. 
absu_speed_off = globalPropertyi("tu154b2/custom/switchers/console/absu_speed_off") -- отключение 1 и 2
absu_speed_prepare = globalPropertyi("tu154b2/custom/switchers/console/absu_speed_prepare") -- подготовка
absu_speed_us_right_left = globalPropertyi("tu154b2/custom/switchers/console/absu_speed_us_right_left") -- подготовка

absu_roll_ch_on = globalPropertyi("tu154b2/custom/switchers/console/absu_roll_ch_on") -- выключатель канал крена
absu_pitch_ch_on = globalPropertyi("tu154b2/custom/switchers/console/absu_pitch_ch_on") -- выключатель канала тангажа
absu_smooth_on = globalPropertyi("tu154b2/custom/switchers/console/absu_smooth_on") -- выключатель "в болтанку"

absu_turn_handle = globalPropertyi("tu154b2/custom/switchers/console/absu_turn_handle") -- ручка поворота
absu_pitch_wheel = globalPropertyf("tu154b2/custom/switchers/console/absu_pitch_wheel") -- колесико спуска, подъема
absu_pitch_wheel_dir = globalPropertyi("tu154b2/custom/switchers/console/absu_pitch_wheel_dir") -- колесико спуска, подъема


hydro_ra56_rud_1 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_rud_1") -- гидропитание РА56 курс
hydro_ra56_rud_2 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_rud_2") -- гидропитание РА56 курс
hydro_ra56_rud_3 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_rud_3") -- гидропитание РА56 курс

hydro_ra56_ail_1 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_ail_1") -- гидропитание РА56 крен
hydro_ra56_ail_2 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_ail_2") -- гидропитание РА56 крен
hydro_ra56_ail_3 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_ail_3") -- гидропитание РА56 крен

hydro_ra56_elev_1 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_elev_1") -- гидропитание РА56 тангаж
hydro_ra56_elev_2 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_elev_2") -- гидропитание РА56 тангаж
hydro_ra56_elev_3 = globalPropertyi("tu154b2/custom/switchers/eng/hydro_ra56_elev_3") -- гидропитание РА56 тангаж


hydro_circuit_auto_man = globalPropertyi("tu154b2/custom/switchers/eng/hydro_circuit_auto_man") -- кольцевание автомат - ручное
hydro_long_control = globalPropertyi("tu154b2/custom/switchers/eng/hydro_long_control") -- продольная управляемость

hydro_circuit_auto_man_cap = globalPropertyi("tu154b2/custom/switchers/eng/hydro_circuit_auto_man_cap") -- кольцевание автомат - ручное
hydro_long_control_cap = globalPropertyi("tu154b2/custom/switchers/eng/hydro_long_control_cap") -- продольная управляемость

ZK_select = globalPropertyi("tu154b2/custom/switchers/ZK_select") -- 
nav_select = globalPropertyi("tu154b2/custom/switchers/nav_select") -- 
vbe_select = globalPropertyi("tu154b2/custom/switchers/vbe_select") -- 


-- buttons
absu_zk = globalPropertyi("tu154b2/custom/buttons/console/absu_zk") -- кнопка ЗК на панели АБСУ
absu_reset = globalPropertyi("tu154b2/custom/buttons/console/absu_reset") -- кнопка сброс программы на панели АБСУ
absu_nvu = globalPropertyi("tu154b2/custom/buttons/console/absu_nvu") -- кнопка НВУ на панели АБСУ
absu_az1 = globalPropertyi("tu154b2/custom/buttons/console/absu_az1") -- кнопка АЗ 1 на панели АБСУ
absu_az2 = globalPropertyi("tu154b2/custom/buttons/console/absu_az2") -- кнопка АЗ 2 на панели АБСУ
absu_app = globalPropertyi("tu154b2/custom/buttons/console/absu_app") -- кнопка заход на панели АБСУ
absu_gs = globalPropertyi("tu154b2/custom/buttons/console/absu_gs") -- кнопка глиссада на панели АБСУ
absu_stab_m = globalPropertyi("tu154b2/custom/buttons/console/absu_stab_m") -- кнопка M на панели АБСУ
absu_stab_v = globalPropertyi("tu154b2/custom/buttons/console/absu_stab_v") -- кнопка V на панели АБСУ
absu_stab_h = globalPropertyi("tu154b2/custom/buttons/console/absu_stab_h") -- кнопка H на панели АБСУ
absu_stab = globalPropertyi("tu154b2/custom/buttons/console/absu_stab") -- кнопка СТАБ на панели АБСУ

absu_az1_arm = globalPropertyi("tu154b2/custom/buttons/console/absu_az1_arm")
absu_az2_arm = globalPropertyi("tu154b2/custom/buttons/console/absu_az2_arm")
absu_nvu_arm = globalPropertyi("tu154b2/custom/buttons/console/absu_nvu_arm")
absu_app_arm = globalPropertyi("tu154b2/custom/buttons/console/absu_app_arm")
absu_gs_arm = globalPropertyi("tu154b2/custom/buttons/console/absu_gs_arm")

absu_arrest = globalPropertyi("tu154b2/custom/buttons/console/absu_arrest") -- кнопки арретировки МГВ
absu_speed_test_1 = globalPropertyi("tu154b2/custom/buttons/console/absu_speed_test_1") -- кнопка првоерки СТУ нижняя
absu_speed_test_2 = globalPropertyi("tu154b2/custom/buttons/console/absu_speed_test_2") -- кнопка првоерки СТУ верхняя

absu_stab_speed = globalPropertyi("tu154b2/custom/buttons/console/absu_stab_speed") -- кнопка C на панели АБСУ
absu_throt_off_1 = globalPropertyi("tu154b2/custom/buttons/console/absu_throt_off_1") -- кнопка откл Г1 на панели АБСУ
absu_throt_off_2 = globalPropertyi("tu154b2/custom/buttons/console/absu_throt_off_2") -- кнопка откл Г2 на панели АБСУ
absu_throt_off_3 = globalPropertyi("tu154b2/custom/buttons/console/absu_throt_off_3") -- кнопка откл Г3 на панели АБСУ


-- caps
absu_arrest_cap = globalPropertyi("tu154b2/custom/buttons/console/absu_arrest_cap") -- кнопка првоерки СТУ верхняя
absu_smooth_on_cap = globalPropertyi("tu154b2/custom/switchers/console/absu_smooth_on_cap") -- выключатель "в болтанку"
absu_speed_prepare_cap = globalPropertyi("tu154b2/custom/switchers/console/absu_speed_prepare_cap") -- подготовка
absu_speed_off_cap = globalPropertyi("tu154b2/custom/switchers/console/absu_speed_off_cap") -- отключение 1 и 2

-- lamps
absu_zk_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_zk") -- АБСУ ЗК
absu_reset_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_reset") -- АБСУ ЗК
absu_nvu_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_nvu") -- АБСУ ЗК
absu_az1_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_az1") -- АБСУ ЗК
absu_az2_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_az2") -- АБСУ ЗК
absu_app_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_app") -- АБСУ ЗК
absu_gz_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_gz") -- АБСУ ЗК
absu_stab_m_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_stab_m") -- АБСУ ЗК
absu_stab_v_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_stab_v") -- АБСУ ЗК
absu_stab_h_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_stab_h") -- АБСУ ЗК
absu_stab_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_stab") -- АБСУ ЗК
absu_stab_spd_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_stab_spd") -- АБСУ ЗК
absu_thro1_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_thro1") -- АБСУ ЗК
absu_thro2_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_thro2") -- АБСУ ЗК
absu_thro3_lamp = globalPropertyf("tu154b2/custom/lights/button/absu_thro3") -- АБСУ ЗК

stu_roll_lamp = globalPropertyf("tu154b2/custom/lights/small/stu_roll") -- крен
stu_pitch_lamp = globalPropertyf("tu154b2/custom/lights/small/stu_pitch") -- тангаж
stu_toga_lamp = globalPropertyf("tu154b2/custom/lights/small/stu_toga") -- УХОД

at_1_lamp = globalPropertyf("tu154b2/custom/lights/small/at_1") -- АТ 1
at_2_lamp = globalPropertyf("tu154b2/custom/lights/small/at_2") -- АТ 2

course_lim = globalPropertyf("tu154b2/custom/lights/course_lim") -- выход за пределы курса
gs_lim = globalPropertyf("tu154b2/custom/lights/gs_lim") -- выход за пределы глиссады




-- forward panel lamps
wrong_trimm = globalPropertyf("tu154b2/custom/lights/wrong_trimm") -- ложное триммирование
controll_roll = globalPropertyf("tu154b2/custom/lights/controll_roll") -- управляй креном
controll_pitch = globalPropertyf("tu154b2/custom/lights/controll_pitch") -- управляй тангажом
yoke_sign = globalPropertyf("tu154b2/custom/lights/yoke_sign") -- сигнализация ухода на второй круг в штурвальном режиме
triangle = globalPropertyf("tu154b2/custom/lights/triangle") -- интегральный сигнальный огонь
controll_thrust = globalPropertyf("tu154b2/custom/lights/controll_thrust") -- управляй тягой

toga = globalPropertyf("tu154b2/custom/lights/toga") -- уход

course = globalPropertyf("tu154b2/custom/lights/course") -- КУРС
glideslope = globalPropertyf("tu154b2/custom/lights/glideslope") -- ГЛИСС
zk_lamp = globalPropertyf("tu154b2/custom/lights/zk_lamp") -- ЗК
thrust_automat = globalPropertyf("tu154b2/custom/lights/thrust_automat") -- автомат тяги
stab_roll = globalPropertyf("tu154b2/custom/lights/stab_roll") -- стабилизация боков
stab_pitch = globalPropertyf("tu154b2/custom/lights/stab_pitch") -- стабилизация продольная
nvu_lamp = globalPropertyf("tu154b2/custom/lights/nvu_lamp") -- НВУ
vor_lamp = globalPropertyf("tu154b2/custom/lights/vor_lamp") -- VOR

stab_h = globalPropertyf("tu154b2/custom/lights/stab_h") -- стаб H
stab_v = globalPropertyf("tu154b2/custom/lights/stab_v") -- стаб V
stab_m = globalPropertyf("tu154b2/custom/lights/stab_m") -- стаб M

pitch_control_fail = globalPropertyf("tu154b2/custom/lights/pitch_control_fail") -- продол управл
roll_control_fail = globalPropertyf("tu154b2/custom/lights/roll_control_fail") -- боков управл

absu_work = globalPropertyf("tu154b2/custom/lights/absu_work") -- испр АБСУ
work_state = globalPropertyi("tu154b2/custom/failures/absu_work_state")
sns_lamp = globalPropertyf("tu154b2/custom/lights/sns_lamp") -- SNS lamp



-- eng panel lamps
ra56_roll_fail_1 = globalPropertyf("tu154b2/custom/lights/ra56_roll_fail_1") -- отказ РА56 крен
ra56_roll_fail_2 = globalPropertyf("tu154b2/custom/lights/ra56_roll_fail_2") -- отказ РА56 крен
ra56_roll_fail_3 = globalPropertyf("tu154b2/custom/lights/ra56_roll_fail_3") -- отказ РА56 крен

ra56_pitch_fail_1 = globalPropertyf("tu154b2/custom/lights/ra56_pitch_fail_1") -- отказ РА56 тангаж
ra56_pitch_fail_2 = globalPropertyf("tu154b2/custom/lights/ra56_pitch_fail_2") -- отказ РА56 тангаж
ra56_pitch_fail_3 = globalPropertyf("tu154b2/custom/lights/ra56_pitch_fail_3") -- отказ РА56 тангаж

ra56_course_fail_1 = globalPropertyf("tu154b2/custom/lights/ra56_course_fail_1") -- отказ РА56 курс
ra56_course_fail_2 = globalPropertyf("tu154b2/custom/lights/ra56_course_fail_2") -- отказ РА56 курс
ra56_course_fail_3 = globalPropertyf("tu154b2/custom/lights/ra56_course_fail_3") -- отказ РА56 курс

eng_at_on_lamp = globalPropertyf("tu154b2/custom/lights/engines/eng_at_on") -- АТ включен

-- other sources
lamp_test = globalPropertyi("tu154b2/custom/buttons/lamp_test_front") -- кнопка проверки ламп на передней панели	0
day_night_set = globalPropertyf("tu154b2/custom/lights/day_night_set") -- переключатель день - ночь. 0 - день, 1 - ночь. приглушает яркость сигнальных ламп.
day_night_set_eng = globalPropertyf("tu154b2/custom/lights/day_night_set_eng")

lamp_test_eng = globalPropertyi("tu154b2/custom/buttons/lamp_test_pa56") -- кнопка проверки ламп на панели	БИ


-- 

roll_main_mode = globalPropertyi("tu154b2/custom/absu/roll_main_mode") -- основной режим АБСУ по крену. 0 - выкл, 1 - штурвальный - 2 - стаб
pitch_main_mode = globalPropertyi("tu154b2/custom/absu/pitch_main_mode") -- основной режим АБСУ по тангажу. 0 - выкл, 1 - штурвальный - 2 - стаб

roll_sub_mode = globalPropertyi("tu154b2/custom/absu/roll_sub_mode") -- режим АБСУ по крену. 0 - выкл, 1 - стаб, 2 - ЗК, 3 - НВУ, 4 - АЗ1, 5 - АЗ2, 6 - заход
pitch_sub_mode = globalPropertyi("tu154b2/custom/absu/pitch_sub_mode") -- режим АБСУ по тангажу. 0 - выкл, 1 - стаб, 2 - V, 3 - M, 4 - H, 5 - глисс, 6 - уход

stu_mode = globalPropertyi("tu154b2/custom/absu/stu_mode") -- режимы автомата тяги 0 - выкл, 1 - вкл, 2 - готов, 3 стаб, 4 - уход	

absu_throt_off_1 = globalPropertyi("tu154b2/custom/buttons/console/absu_throt_off_1") -- кнопка откл Г1 на панели АБСУ
absu_throt_off_2 = globalPropertyi("tu154b2/custom/buttons/console/absu_throt_off_2") -- кнопка откл Г2 на панели АБСУ
absu_throt_off_3 = globalPropertyi("tu154b2/custom/buttons/console/absu_throt_off_3") -- кнопка откл Г3 на панели АБСУ


absu_pnp_mode_1 = globalPropertyi("tu154b2/custom/absu/absu_pnp_mode_1") -- режим индикации ПНП. 0 = off, 1 = НВУ, 2 = VOR1, 3 = VOR2, 4 = ПС
absu_pnp_mode_2 = globalPropertyi("tu154b2/custom/absu/absu_pnp_mode_2") -- режим индикации ПНП. 0 = off, 1 = НВУ, 2 = VOR1, 3 = VOR2, 4 = ПС

absu_course_out = globalPropertyi("tu154b2/custom/absu_course_out") -- flying outside the course limits
absu_gs_out = globalPropertyi("tu154b2/custom/absu_gs_out") -- flying outside the course limits



sau_stu_on = globalPropertyi("tu154b2/custom/switchers/ovhd/sau_stu_on")  -- САУ СТУ выключатель

tks_fail_left = globalPropertyi("tu154b2/custom/tks/fail_left") -- флаг отказа
tks_fail_right = globalPropertyi("tu154b2/custom/tks/fail_right") -- флаг отказа


elev_trimm_switcher = globalPropertyi("tu154b2/custom/controll/elev_trimm_switcher_L") -- ручка управления триммером РВ. -1 - пикирование, 0 - нейтр, +1 кабрирование
elev_trimm_switcher2 = globalPropertyi("tu154b2/custom/controll/elev_trimm_switcher_R") -- ручка управления триммером РВ. -1 - пикирование, 0 - нейтр, +1 кабрирование
emerg_elev_trimm = globalPropertyi("tu154b2/custom/switchers/console/emerg_elev_trimm") -- аварийное управление триммером


-- power
bus27_volt_left = globalPropertyf("tu154b2/custom/elec/bus27_volt_left")
bus27_volt_right = globalPropertyf("tu154b2/custom/elec/bus27_volt_right")

int_pitch_trim = globalPropertyf("tu154b2/custom/trimmers/int_pitch_trim") -- положение триммера руля высоты
absu_pitch_trimm = globalPropertyi("tu154b2/custom/absu/absu_pitch_trimm") -- комманда триммеру от АБСУ. +1 = вверх, -1 = ввениз


-- engines
eng1_N1 = globalProperty("sim/flightmodel/engine/ENGN_N1_[0]") -- engine 1 rpm
eng2_N1 = globalProperty("sim/flightmodel/engine/ENGN_N1_[1]") -- engine 2 rpm
eng3_N1 = globalProperty("sim/flightmodel/engine/ENGN_N1_[2]") -- engine 3 rpm


damp_roll_lamp = globalPropertyi("tu154b2/custom/absu/damp_roll_lamp") -- 
damp_pitch_lamp = globalPropertyi("tu154b2/custom/absu/damp_pitch_lamp") -- 
damp_yaw_lamp = globalPropertyi("tu154b2/custom/absu/damp_yaw_lamp") -- 
roll_contr_lamp = globalPropertyi("tu154b2/custom/absu/roll_contr_lamp") -- 
pitch_contr_lamp = globalPropertyi("tu154b2/custom/absu/pitch_contr_lamp") -- 
man_roll_lamp = globalPropertyi("tu154b2/custom/absu/man_roll_lamp") -- 
man_pitch_lamp = globalPropertyi("tu154b2/custom/absu/man_pitch_lamp") -- 
man_toga_lamp = globalPropertyi("tu154b2/custom/absu/man_toga_lamp") -- 
triangle_lamp_signal = globalPropertyi("tu154b2/custom/absu/triangle_lamp_signal") -- 


-- failures
absu_ra56_roll_fail = globalPropertyi("tu154b2/custom/failures/absu_ra56_roll_fail") -- отказ ra56
absu_ra56_pitch_fail = globalPropertyi("tu154b2/custom/failures/absu_ra56_pitch_fail") -- отказ ra56
absu_ra56_yaw_fail = globalPropertyi("tu154b2/custom/failures/absu_ra56_yaw_fail") -- отказ ra56

absu_at1_fail = globalPropertyi("tu154b2/custom/failures/absu_at1_fail") -- отказ AT
absu_at2_fail = globalPropertyi("tu154b2/custom/failures/absu_at2_fail") -- отказ AT

absu_damp_roll_fail = globalPropertyi("tu154b2/custom/failures/absu_damp_roll_fail") -- отказ демперов крена
absu_damp_pitch_fail = globalPropertyi("tu154b2/custom/failures/absu_damp_pitch_fail") -- отказ демперов тангажа
absu_damp_yaw_fail = globalPropertyi("tu154b2/custom/failures/absu_damp_yaw_fail") -- отказ демперов курса
absu_contr_roll_fail = globalPropertyi("tu154b2/custom/failures/absu_contr_roll_fail") -- отказ бокового управления
absu_contr_pitch_fail = globalPropertyi("tu154b2/custom/failures/absu_contr_pitch_fail") -- отказ продольного управления
absu_calc_toga_fail = globalPropertyi("tu154b2/custom/failures/absu_calc_toga_fail") -- отказ вычислителя УХОД
absu_calc_roll_fail = globalPropertyi("tu154b2/custom/failures/absu_calc_roll_fail") -- отказ бокового канала СТУ
absu_calc_pitch_fail = globalPropertyi("tu154b2/custom/failures/absu_calc_pitch_fail") -- отказ продольного канала СТУ
man_at = globalPropertyi("tu154b2/custom/failures/absu_man_at")
absu_power = globalPropertyi("tu154b2/custom/absu_power_27")
bdlu_fail = globalPropertyi("tu154b2/custom/failures/absu_bdlu_fail")
test_stu = globalPropertyi("tu154b2/custom/failures/absu_stu_test")
test_vu = globalPropertyi("tu154b2/custom/failures/absu_vu_test")
absu_power_cc = globalPropertyf("tu154b2/custom/absu_power_cc") -- потребление тока АБСУ
gen_1_bus_auto = globalPropertyi("sim/custom/elec/gen_1_bus_auto") --
gen_2_bus_auto = globalPropertyi("sim/custom/elec/gen_2_bus_auto") --
gen_3_bus_auto = globalPropertyi("sim/custom/elec/gen_3_bus_auto") ---
gen_1_bus_auto_cap = globalPropertyi("sim/custom/elec/gen_1_bus_auto_cap") --
gen_2_bus_auto_cap = globalPropertyi("sim/custom/elec/gen_2_bus_auto_cap") --
gen_3_bus_auto_cap = globalPropertyi("sim/custom/elec/gen_3_bus_auto_cap") --
vent = globalPropertyi("tu154b2/custom/switchers/ovhd/vent_3")
trimm_1 = globalPropertyi("sim/custom/b2/elev_trimm_1_pk")
trimm_2 = globalPropertyi("sim/custom/b2/elev_trimm_2_pk")
trimm_1_cap = globalPropertyi("sim/custom/b2/elev_trimm_1_pk_cap")
trimm_2_cap = globalPropertyi("sim/custom/b2/elev_trimm_2_pk_cap")
-- Smart Copilot
ismaster = globalPropertyf("tu154b2/crew/ismaster") -- Master. 0 = plugin not found, 1 = slave 2 = master
hascontrol_1 = globalPropertyf("tu154b2/crew/hascontrol_1") -- Have control. 0 = plugin not found, 1 = no control 2 = has control
pilot_Z = globalPropertyf("sim/aircraft/view/acf_peZ")
pilot_X = globalPropertyf("sim/aircraft/view/acf_peX")
pilot_head = globalPropertyi("sim/graphics/view/pilots_head_psi")
nvu_rez = globalPropertyf("tu154b2/custom/lights/nvu_no_reserve")

lamp_1 = globalPropertyi("tu154b2/custom/failures/lamp_3")
lamp_2 = globalPropertyi("tu154b2/custom/failures/lamp_4")
lamp_3 = globalPropertyi("tu154b2/custom/failures/lamp_5")
lamp_4 = globalPropertyi("tu154b2/custom/failures/lamp_6")

spu_sw = globalPropertyi("tu154b2/custom/switchers/spu_3_source")


local button_dn_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-5_press_L.wav')
local button_up_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-5_release_L.wav')
local button_dn_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-5_press_R.wav')
local button_up_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-5_release_R.wav')
local button2_dn_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-6_press_L.wav')
local button2_up_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-6_release_L.wav')
local button2_dn_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-6_press_R.wav')
local button2_up_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/PN-6_release_R.wav')
local button_sound_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/pn6_small_press_L.wav')
local button_sound_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/pn6_small_press_R.wav')
local button_sound_rel_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/pn6_small_release_L.wav')
local button_sound_rel_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/pn6_small_release_R.wav')
local rotary_sound_L = loadSample(moduleDirectory .. '/Custom Sounds/plastic_switch_L.wav')
local switcher_sound_L = loadSample(moduleDirectory .. '/Custom Sounds/metal_switch_L.wav')
local cap_sound_L = loadSample(moduleDirectory .. '/Custom Sounds/cap_L.wav')
local rotary_sound_R = loadSample(moduleDirectory .. '/Custom Sounds/plastic_switch_R.wav')
local switcher_sound_R = loadSample(moduleDirectory .. '/Custom Sounds/metal_switch_R.wav')
local cap_sound_R = loadSample(moduleDirectory .. '/Custom Sounds/cap_R.wav')
local at_spd_press_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/at_sp_up_L.wav')
local at_spd_press_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/at_sp_up_R.wav')
local at_spd_rel_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/at_sp_dn_L.wav')
local at_spd_rel_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/at_sp_dn_R.wav')
local switcher_small_L = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/switch_small_L.wav')
local switcher_small_R = loadSample(moduleDirectory .. '/Custom Sounds/new_snds/switch_small_R.wav')

local panel_left_x=-0.15086992
local panel_left_z=-22.747082
local panel_right_x=0.13603286
local panel_right_z=-22.841835
local panel_eng_x=0.64619887
local panel_eng_z=-21.590057
local panel_front_x=0.24945948
local panel_front_z=-23.026344
local dist_gain=5


local function inn_balance (src_x, src_z, x, z , cam_hdg)

	local hdg_rad = math.rad(cam_hdg)
	-- local x_s = acf_x + src_x * math.cos(hdg_rad) - src_z * math.sin(hdg_rad)
	-- local z_s = acf_z + src_x * math.sin(hdg_rad) + src_z * math.cos(hdg_rad)
	local dist = math.sqrt(math.pow(src_x - x, 2) + math.pow(src_z - z, 2))
	
	if dist < 1 then dist = 1 end
	
	local angle2source = cam_hdg + math.deg(math.atan2(x - src_x, z - src_z)) -- angle from camera to the source
	while angle2source > 180 do angle2source = angle2source - 360 end
	while angle2source < -180 do angle2source = angle2source + 360 end
	local ch_L = (0.2/math.pow(dist,2) + (1 + math.sin(math.rad(angle2source))) ) 
	local ch_R = (0.2/math.pow(dist,2) + (1 + math.sin(math.rad(-angle2source))) )
	if ch_L > 1 then ch_L = 1 end
	if ch_R > 1 then ch_R = 1 end

	
	-- local ch_L = 0.4 + (1 + math.sin(math.rad(cam_hdg))) * 0.7 * 0.6 + (1 - dist / 20)	
	
	-- local ch_R = 0.4 + (1 + math.sin(math.rad(-cam_hdg))) * 0.7 * 0.6 + (1 - dist / 20)
	
	return ch_L, ch_R
end




local passed = get(frame_time)
local notLoaded = true
local start_timer = 0

local function sw_reset()

	if get(eng1_N1) < 5 and get(eng2_N1) < 5 and get(eng3_N1) < 5 then
		set(absu_needles_on, 0)
		set(absu_nav_on, 0)
		set(absu_speed_prepare, 0)
		
		set(absu_roll_ch_on, 0)
		set(absu_pitch_ch_on, 0)
		
		--[[
		set(hydro_ra56_rud_1, 0)
		set(hydro_ra56_rud_2, 0)
		set(hydro_ra56_rud_3, 0)
		
		set(hydro_ra56_ail_1, 0)
		set(hydro_ra56_ail_2, 0)
		set(hydro_ra56_ail_3, 0)
		
		set(hydro_ra56_elev_1, 0)
		set(hydro_ra56_elev_2, 0)
		set(hydro_ra56_elev_3, 0)
		--]]
		
	end
	
	notLoaded = false

end




-- sounds


local changes_left_prev=0
local changes_left_but_prev=0
local changes_right_prev=0
local changes_right_but_prev=0
local changes_eng_prev=0

local function buttons()

	local changes_left= get(absu_zk) + get(absu_reset) + get(absu_nvu) + get(absu_az1) + get(absu_az2) + get(absu_app) + get(absu_gs) + get(absu_stab_m) + get(absu_stab_v) + get(absu_stab_h) + get(absu_stab)
	local changes_left_but=get(absu_arrest)
	local changes_right= get(absu_stab_speed) + get(absu_throt_off_1) + get(absu_throt_off_2) + get(absu_throt_off_3)  
	local changes_right_but=get(absu_speed_test_1) + get(absu_speed_test_2)
	local changes_eng=get(lamp_test_eng)
	
	if  changes_left_prev<changes_left then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_left_x, panel_left_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*250
		gain_R=gain_R*250
		local dist=1
		if z_pos-panel_left_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_left_z,2)+math.pow(x_pos-panel_left_x,2))/dist_gain)
		end
		setSampleGain(button_dn_L,gain_L*dist)
		setSampleGain(button_dn_R,gain_R*dist)
		playSample(button_dn_L, false)
		playSample(button_dn_R, false)
	end
	
	if  changes_left_prev>changes_left then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_left_x, panel_left_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*250
		gain_R=gain_R*250
		local dist=1
		if z_pos-panel_left_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_left_z,2)+math.pow(x_pos-panel_left_x,2))/dist_gain)
		end
		setSampleGain(button_up_L,gain_L*dist)
		setSampleGain(button_up_R,gain_R*dist)
		playSample(button_up_L, false)
		playSample(button_up_R, false)
	end

	if  changes_left_but_prev<changes_left_but then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_left_x, panel_left_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*600
		gain_R=gain_R*600
		local dist=1
		if z_pos-panel_left_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_left_z,2)+math.pow(x_pos-panel_left_x,2))/dist_gain)
		end
		setSampleGain(button_sound_L,gain_L*dist)
		setSampleGain(button_sound_R,gain_R*dist)
		playSample(button_sound_L, false)
		playSample(button_sound_R, false)
	end
	
	if  changes_left_but_prev>changes_left_but then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_left_x, panel_left_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*600
		gain_R=gain_R*600
		local dist=1
		if z_pos-panel_left_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_left_z,2)+math.pow(x_pos-panel_left_x,2))/dist_gain)
		end
		setSampleGain(button_sound_L,gain_L*dist)
		setSampleGain(button_sound_R,gain_R*dist)
		playSample(button_sound_rel_L, false)
		playSample(button_sound_rel_R, false)
	end
	
	if  changes_right_prev<changes_right then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*250
		gain_R=gain_R*250
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		setSampleGain(button2_dn_L,gain_L*dist)
		setSampleGain(button2_dn_R,gain_R*dist)
		playSample(button2_dn_L, false)
		playSample(button2_dn_R, false)
	end
   
	if  changes_right_prev>changes_right then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*250
		gain_R=gain_R*250
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		setSampleGain(button2_up_L,gain_L*dist)
		setSampleGain(button2_up_R,gain_R*dist)
		playSample(button2_up_L, false)
		playSample(button2_up_R, false)
	end

	if  changes_right_but_prev<changes_right_but then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*600
		gain_R=gain_R*600
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		setSampleGain(button_sound_L,gain_L*dist)
		setSampleGain(button_sound_R,gain_R*dist)
		playSample(button_sound_L, false)
		playSample(button_sound_R, false)
	end
	
	if  changes_right_but_prev>changes_right_but then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*600
		gain_R=gain_R*600
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		setSampleGain(button_sound_L,gain_L*dist)
		setSampleGain(button_sound_R,gain_R*dist)
		playSample(button_sound_rel_L, false)
		playSample(button_sound_rel_R, false)
	end

	if changes_eng_prev~=changes_eng then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_eng_x, panel_eng_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_eng_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_eng_z,2)+math.pow(x_pos-panel_eng_x,2))/dist_gain)
		end
		setSampleGain(button_sound_L,gain_L*dist)
		setSampleGain(button_sound_R,gain_R*dist)
		playSample(button_sound_L, false)
		playSample(button_sound_R, false)
	end



	
    changes_left_prev=changes_left
    changes_left_but_prev= changes_left_but
    changes_right_prev=changes_right
    changes_right_but_prev=changes_right_but
	changes_eng_prev=changes_eng
	
end 


local changes_left_sw_prev=0
local changes_right_sw_prev=0
local changes_left_rot_sw_prev=0
local changes_right_rot_sw_prev=0
local changes_front_sw_prev=0
local changes_eng_sw_prev=0
local changes_spu_prev=0
local changes_spd_prev = 0


local function switchers()


	local changes_left=get(absu_nav_on) + get(absu_landing_on) + get(absu_needles_on) + get(absu_roll_ch_on) + get(absu_pitch_ch_on) + get(absu_smooth_on)
	local changes_spd = get(absu_speed_change)
	local changes_right= get(absu_speed_off) + get(absu_speed_prepare) + get(absu_speed_us_right_left)
	local changes_left_rot=get(absu_zpu_sel)
	local changes_right_rot=get(absu_speed_mode)
	local changes_front=get(ZK_select) + get(nav_select) + get(vbe_select)
	local changes_eng=get(hydro_ra56_rud_1) + get(hydro_ra56_rud_2) + get(hydro_ra56_rud_3)+ get(hydro_ra56_ail_1) + get(hydro_ra56_ail_2) + get(hydro_ra56_ail_3)+ get(hydro_ra56_elev_1) + get(hydro_ra56_elev_2) + get(hydro_ra56_elev_3)+ get(hydro_circuit_auto_man) + get(hydro_long_control)+ get(gen_1_bus_auto) + get(gen_2_bus_auto) + get(gen_3_bus_auto)+get(vent)+get(trimm_1)+get(trimm_2)
	local changes_spu=get(spu_sw)
	
	if changes_left_sw_prev~=changes_left then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_left_x, panel_left_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_left_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_left_z,2)+math.pow(x_pos-panel_left_x,2))/dist_gain)
		end
		setSampleGain(switcher_small_L,gain_L*dist)
		setSampleGain(switcher_small_R,gain_R*dist)
		playSample(switcher_small_L, false)
		playSample(switcher_small_R, false)
	end
	if changes_left_rot_sw_prev~=changes_left_rot then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_left_x, panel_left_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_left_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_left_z,2)+math.pow(x_pos-panel_left_x,2))/dist_gain)
		end
		setSampleGain(rotary_sound_L,gain_L*dist)
		setSampleGain(rotary_sound_R,gain_R*dist)
		playSample(rotary_sound_L, false)
		playSample(rotary_sound_R, false)
	end
	
	if changes_right_sw_prev~=changes_right then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		setSampleGain(switcher_small_L,gain_L*dist)
		setSampleGain(switcher_small_R,gain_R*dist)
		playSample(switcher_small_L, false)
		playSample(switcher_small_R, false)
	end
	
	if changes_right_rot_sw_prev~=changes_right_rot then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		setSampleGain(rotary_sound_L,gain_L*dist)
		setSampleGain(rotary_sound_R,gain_R*dist)
		playSample(rotary_sound_L, false)
		playSample(rotary_sound_R, false)
	end
	
	if changes_front_sw_prev~=changes_front then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_front_x, panel_front_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_front_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_front_z,2)+math.pow(x_pos-panel_front_x,2))/dist_gain)
		end
		setSampleGain(switcher_sound_L,gain_L*dist)
		setSampleGain(switcher_sound_R,gain_R*dist)
		playSample(switcher_sound_L, false)
		playSample(switcher_sound_R, false)
	end
	
	if changes_eng_sw_prev~=changes_eng then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_eng_x, panel_eng_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_eng_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_eng_z,2)+math.pow(x_pos-panel_eng_x,2))/dist_gain)
		end
		setSampleGain(switcher_sound_L,gain_L*dist)
		setSampleGain(switcher_sound_R,gain_R*dist)
		playSample(switcher_sound_L, false)
		playSample(switcher_sound_R, false)
	end
	
	if changes_spu_prev~=changes_spu then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_eng_x, panel_eng_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_eng_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_eng_z,2)+math.pow(x_pos-panel_eng_x,2))/dist_gain)
		end
		setSampleGain(rotary_sound_L,gain_L*dist)
		setSampleGain(rotary_sound_R,gain_R*dist)
		playSample(rotary_sound_L, false)
		playSample(rotary_sound_R, false)
	end
	
	if changes_spd~=changes_spd_prev then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		
		if changes_spd == 0 then
			setSampleGain(at_spd_rel_L,gain_L*dist)
			setSampleGain(at_spd_rel_R,gain_R*dist)
			playSample(at_spd_rel_L, false)
			playSample(at_spd_rel_R, false)
		else
			setSampleGain(at_spd_press_L,gain_L*dist)
			setSampleGain(at_spd_press_R,gain_R*dist)
			playSample(at_spd_press_R, false)
			playSample(at_spd_press_L, false)
		end
	end
	
	changes_left_sw_prev=changes_left
	changes_right_sw_prev=changes_right
	changes_left_rot_sw_prev=changes_left_rot
	changes_right_rot_sw_prev=changes_right_rot
	changes_front_sw_prev=changes_front
	changes_eng_sw_prev=changes_eng
	changes_spu_prev=changes_spu
	changes_spd_prev = changes_spd
	
	-- pitch wheel

	local wheel = get(absu_pitch_wheel) 
	wheel = wheel + get(absu_pitch_wheel_dir) * get(frame_time) * 10
	
	while wheel > 20 do wheel = wheel - 20 end
	while wheel < -20 do wheel = wheel + 20 end 
	

	set(absu_pitch_wheel, wheel)
	
	-- turn handle
	
	if math.abs(get(absu_turn_handle)) <= 1 then set(absu_turn_handle, 0) end
	
	
	
end


local changes_left_cap_prev=0
local changes_right_cap_prev=0
local changes_eng_cap_prev=0

local function caps()
	
	local changes_left=get(absu_arrest_cap) + get(absu_smooth_on_cap)
	local changes_right=get(absu_speed_prepare_cap) + get(absu_speed_off_cap)
	local changes_eng=get(hydro_circuit_auto_man_cap) + get(hydro_long_control_cap)+ get(gen_1_bus_auto_cap) + get(gen_2_bus_auto_cap) + get(gen_3_bus_auto_cap)+get(trimm_1_cap)+get(trimm_2_cap)
	
	
	if changes_left_cap_prev~=changes_left then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_left_x, panel_left_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_left_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_left_z,2)+math.pow(x_pos-panel_left_x,2))/dist_gain)
		end
		setSampleGain(cap_sound_L,gain_L*dist)
		setSampleGain(cap_sound_R,gain_R*dist)
		playSample(cap_sound_L, false)
		playSample(cap_sound_R, false)
	end
	
	if changes_right_cap_prev~=changes_right then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_right_x, panel_right_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_right_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_right_z,2)+math.pow(x_pos-panel_right_x,2))/dist_gain)
		end
		setSampleGain(cap_sound_L,gain_L*dist)
		setSampleGain(cap_sound_R,gain_R*dist)
		playSample(cap_sound_L, false)
		playSample(cap_sound_R, false)
	end
	
	if changes_eng_cap_prev~=changes_eng then
		local z_pos=get(pilot_Z)
		local z_pos=get(pilot_Z)
		local x_pos=get(pilot_X)
		local plt_hdg=get(pilot_head)
		local gain_L, gain_R = inn_balance (panel_eng_x, panel_eng_z, x_pos, z_pos , plt_hdg)
		gain_L=gain_L*1000
		gain_R=gain_R*1000
		local dist=1
		if z_pos-panel_eng_z~=0 then
			dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_eng_z,2)+math.pow(x_pos-panel_eng_x,2))/dist_gain)
		end
		setSampleGain(cap_sound_L,gain_L*dist)
		setSampleGain(cap_sound_R,gain_R*dist)
		playSample(cap_sound_L, false)
		playSample(cap_sound_R, false)
	end
	
	changes_left_cap_prev=changes_left
	changes_right_cap_prev=changes_right
	changes_eng_cap_prev=changes_eng
	
	if get(hydro_circuit_auto_man_cap) == 0 then set(hydro_circuit_auto_man, 0) end
	if get(hydro_long_control_cap) == 0 then set(hydro_long_control, 1) end
	


end


local function gauges()

	set(absu_roll_mode, get(roll_main_mode))
	set(absu_pitch_mode, get(pitch_main_mode))



end

local elev_tr_last = get(int_pitch_trim)

local stu_test_1_cntr = 0
local stu_test_2_cntr = 0
local triangle_timer = 0
local triangle_lit = 0

local function lamps()
	local power=bool2int(get(absu_power)>0)
	local power115=get(absu_power_cc)>0
	local day_night = 1 - get(day_night_set) * 0.95
	local day_night_pn = 1 - get(day_night_set) * 0.95
	local day_night_eng = 1 - get(day_night_set_eng) * 0.95
	local test_btn = get(lamp_test) * math.max((get(bus27_volt_right) - 10) / 18.5, 0) * day_night
	
	local lamps_brt = math.max((math.max(get(bus27_volt_left), get(bus27_volt_right)) - 10) / 18.5, 0)
	--local lamps_brt_eng = math.max((math.max(get(bus27_volt_left), get(bus27_volt_right)) - 10) / 18.5, 0)
	local small_lamps_brt = math.max((math.max(get(bus27_volt_left), get(bus27_volt_right)) - 10) / 18.5, 0) -- small lamps and buttons

	local roll_mode = get(roll_main_mode)
	local pitch_mode = get(pitch_main_mode)
	
	local roll_submode = get(roll_sub_mode)
	local pitch_submode = get(pitch_sub_mode)
	
	local pnp_mode=get(absu_pnp_mode_1)
	-- 	button lamps
	local absu_zk_lamp_brt = math.max(bool2int(power115 and roll_submode == 2) * lamps_brt * day_night_pn, 0)
	set(absu_zk_lamp, absu_zk_lamp_brt)
	
	local absu_reset_lamp_brt = math.max(bool2int(power115 and roll_submode == 1 and pitch_submode < 5 and get(absu_nvu_arm)+get(absu_az1_arm)+get(absu_az2_arm)+get(absu_app_arm)+get(absu_gs_arm)==0) * lamps_brt * day_night_pn, 0) 
	set(absu_reset_lamp, absu_reset_lamp_brt)
	
	local absu_nvu_lamp_brt = math.max(bool2int(power115 and (roll_submode == 3 or (get(absu_nvu_arm)==1 and pnp_mode==1))) * lamps_brt * day_night_pn, 0)  * (1 - get(lamp_3))
	set(absu_nvu_lamp, absu_nvu_lamp_brt)
	
	local absu_az1_lamp_brt = math.max(bool2int(power115 and (roll_submode == 4 or (get(absu_az1_arm)==1 and pnp_mode==2))) * lamps_brt * day_night_pn, 0)
	set(absu_az1_lamp, absu_az1_lamp_brt)
	
	local absu_az2_lamp_brt = math.max(bool2int(power115 and (roll_submode == 5 or (get(absu_az2_arm)==1 and pnp_mode==3))) * lamps_brt * day_night_pn, 0)
	set(absu_az2_lamp, absu_az2_lamp_brt)
	
	local absu_app_lamp_brt = math.max(bool2int(power115 and (roll_submode == 6 or roll_submode == 10 or get(absu_app_arm)==2)) * lamps_brt * day_night_pn, 0) 
	set(absu_app_lamp, absu_app_lamp_brt)
	
	local absu_gz_lamp_brt = math.max(bool2int(power115 and (pitch_submode == 5 or pitch_submode == 10)) * lamps_brt * day_night_pn, 0) 
	set(absu_gz_lamp, absu_gz_lamp_brt)
	
	local absu_stab_m_lamp_brt = math.max(bool2int(power115 and pitch_submode == 3) * lamps_brt * day_night_pn, 0)  * (1 - get(lamp_1))
	set(absu_stab_m_lamp, absu_stab_m_lamp_brt)
	
	local absu_stab_v_lamp_brt = math.max(bool2int(power115 and pitch_submode == 2) * lamps_brt * day_night_pn, 0)  * (1 - get(lamp_2))
	set(absu_stab_v_lamp, absu_stab_v_lamp_brt)
	
	local absu_stab_h_lamp_brt = math.max(bool2int(power115 and pitch_submode == 4) * lamps_brt * day_night_pn, 0) 
	set(absu_stab_h_lamp, absu_stab_h_lamp_brt)
	
	--local absu_stab_lamp_brt = math.max(bool2int(pitch_mode == 2 or roll_mode == 2) * lamps_brt * day_night, test_btn)
	set(absu_stab_lamp, 0)
	
	local AT_mode = get(stu_mode)
	
	local absu_stab_spd_lamp_brt = math.max(bool2int(AT_mode > 2) * lamps_brt * day_night_pn, 0)
	set(absu_stab_spd_lamp, absu_stab_spd_lamp_brt)
	
	local absu_thro1_lamp_brt = math.max(bool2int(AT_mode > 2 and get(absu_throt_off_1) == 1) * lamps_brt * day_night_pn, 0)
	set(absu_thro1_lamp, absu_thro1_lamp_brt)
	
	local absu_thro2_lamp_brt = math.max(bool2int(AT_mode > 2 and get(absu_throt_off_2) == 1) * lamps_brt * day_night_pn, 0) 
	set(absu_thro2_lamp, absu_thro2_lamp_brt)
	
	local absu_thro3_lamp_brt = math.max(bool2int(AT_mode > 2 and get(absu_throt_off_3) == 1) * lamps_brt * day_night_pn, 0) 
	set(absu_thro3_lamp, absu_thro3_lamp_brt)

	
	local nav_prep = get(absu_nav_on) == 1
	local land_prep = get(absu_landing_on) == 1
	
	local absu_roll_mod = get(roll_main_mode)
	local absu_pitch_mod = get(pitch_main_mode)
	
	if get(absu_speed_test_2) == 1 and land_prep then
		stu_test_1_cntr = stu_test_1_cntr + passed
	else
		stu_test_1_cntr = 0
	end
	if stu_test_1_cntr >1 then
		set(test_stu,1)
	else
		set(test_stu,0)
	end
	if stu_test_1_cntr >0.3 then
		set(test_vu,1)
	else
		set(test_vu,0)
	end
	local stu_roll_lamp_brt = math.max(bool2int( (land_prep or nav_prep) and get(absu_calc_roll_fail) == 0 and power115) * lamps_brt * day_night_pn, 0) 
	set(stu_roll_lamp, stu_roll_lamp_brt)
	
	local stu_pitch_lamp_brt = math.max(bool2int( land_prep  and get(absu_calc_pitch_fail) == 0 and power115) * lamps_brt * day_night_pn, 0) 
	set(stu_pitch_lamp, stu_pitch_lamp_brt)
	
	local stu_toga_lamp_brt = math.max(bool2int( land_prep  and get(absu_calc_toga_fail) == 0 and power115) * lamps_brt * day_night_pn, 0)
	set(stu_toga_lamp, stu_toga_lamp_brt)
	
	
	local at_off = get(absu_speed_off)
	
	if get(absu_speed_test_1) == 1 and AT_mode > 1 then
		stu_test_2_cntr = stu_test_2_cntr + passed
	else
		stu_test_2_cntr = 0
	end
	
	
	local at_1_lamp_brt = math.max(bool2int(AT_mode > 1 and at_off ~= 1 and stu_test_2_cntr < 8 and get(absu_at1_fail) == 0) * lamps_brt * day_night_pn, 0)
	set(at_1_lamp, at_1_lamp_brt)
	
	local at_2_lamp_brt = math.max(bool2int(AT_mode > 1 and at_off ~= -1 and stu_test_2_cntr < 8.2 and get(absu_at2_fail) == 0) * lamps_brt * day_night_pn, 0)
	set(at_2_lamp, at_2_lamp_brt)
	
	if stu_test_2_cntr >8.3 then
		set(bdlu_fail,1)
	else
		set(bdlu_fail,0)
	end
	
	
	
	-- panel lamps
	
	local elev_tr_now = get(int_pitch_trim)
	local trim_fail = bool2int(get(pitch_main_mode) == 2 and (get(elev_trimm_switcher) ~= 0 or get(elev_trimm_switcher2) ~= 0))
	elev_tr_last = elev_tr_now
	
	local wrong_trimm_brt = math.max(trim_fail * lamps_brt * day_night, test_btn)
	
	if get(ismaster) ~= 1 then
	set(wrong_trimm, wrong_trimm_brt)
	end
	
	
	local controll_roll_brt = math.max(get(man_roll_lamp) * lamps_brt * day_night, test_btn) 
	set(controll_roll, controll_roll_brt)
	
	local controll_pitch_brt = math.max(get(man_pitch_lamp) * lamps_brt * day_night, test_btn)
	set(controll_pitch, controll_pitch_brt)
	
	local yoke_sign_brt = math.max(get(man_toga_lamp) * lamps_brt * day_night, test_btn)
	set(yoke_sign, yoke_sign_brt)
	
	if get(triangle_lamp_signal) == 1 then
		triangle_timer = triangle_timer + passed
		if triangle_timer > 0.3 then 
			triangle_lit = 1 - triangle_lit 
			triangle_timer = 0
		end
		
	else
		triangle_lit = 0
		triangle_timer = 0
	end
	
	
	
	
	
	local triangle_brt = math.max(triangle_lit * lamps_brt * day_night, test_btn)
	set(triangle, triangle_brt)
	
	local controll_thrust_brt = math.max(get(man_at) * lamps_brt * day_night, test_btn)
	set(controll_thrust, controll_thrust_brt)
	
	local toga_brt = math.max(bool2int(pitch_mode == 2 and pitch_submode == 6) * lamps_brt * day_night, test_btn)
	set(toga, toga_brt)
	
	
	local course_lim_brt = math.max(get(absu_course_out) * lamps_brt * day_night, test_btn) 
	set(course_lim, course_lim_brt)
	
	local gs_lim_brt = math.max(get(absu_gs_out) * lamps_brt * day_night, test_btn)
	set(gs_lim, gs_lim_brt)
	
	
	
	local course_brt = math.max(bool2int(roll_mode == 2 and roll_submode == 6) * lamps_brt * day_night, test_btn)
	set(course, course_brt)
	
	local glideslope_brt = math.max(bool2int(pitch_mode == 2 and pitch_submode == 5) * lamps_brt * day_night, test_btn)
	set(glideslope, glideslope_brt)
	
	local zk_lamp_brt = math.max(bool2int(roll_mode == 2 and roll_submode == 2) * lamps_brt * day_night, test_btn)
	set(zk_lamp, zk_lamp_brt)
	
	local thrust_automat_brt = math.max(bool2int(AT_mode > 2) * lamps_brt * day_night, test_btn)
	set(thrust_automat, thrust_automat_brt)
	
	local stab_roll_brt = math.max(bool2int(roll_mode == 2 and (roll_submode == 1 or roll_submode == 10)) * lamps_brt * day_night, test_btn) 
	set(stab_roll, stab_roll_brt)
	
	local stab_pitch_brt = math.max(bool2int(pitch_mode == 2 and (pitch_submode == 1 or pitch_submode == 10)) * lamps_brt * day_night, test_btn)
	set(stab_pitch, stab_pitch_brt)
	
	local nvu_lamp_brt = math.max(bool2int(roll_mode == 2 and roll_submode == 3) * lamps_brt * day_night, test_btn)
	set(nvu_lamp, nvu_lamp_brt)
	
	local vor_lamp_brt = math.max(bool2int(roll_mode == 2 and (roll_submode == 4 or roll_submode == 5)) * lamps_brt * day_night, test_btn)
	set(vor_lamp, vor_lamp_brt)
	
	local sns_lamp_brt = math.max(bool2int(roll_mode >= 1 and roll_submode == 3 and get(nav_select) == 1) * lamps_brt * day_night, test_btn)
	set(sns_lamp, sns_lamp_brt)
	
	
	local stab_h_brt = math.max(bool2int(pitch_mode == 2 and pitch_submode == 4) * lamps_brt * day_night, test_btn)
	set(stab_h, stab_h_brt)
	
	local stab_v_brt = math.max(bool2int(pitch_mode == 2 and pitch_submode == 2) * lamps_brt * day_night, test_btn)
	set(stab_v, stab_v_brt)
	
	local stab_m_brt = math.max(bool2int(pitch_mode == 2 and pitch_submode == 3) * lamps_brt * day_night, test_btn)
	set(stab_m, stab_m_brt)
	
	local pitch_control_fail_brt = math.max(math.max(get(pitch_contr_lamp),(1-get(hydro_long_control))) * lamps_brt * day_night, test_btn)
	set(pitch_control_fail, pitch_control_fail_brt)
	
	local roll_control_fail_brt = math.max(get(roll_contr_lamp) * lamps_brt * day_night, test_btn) 
	set(roll_control_fail, roll_control_fail_brt)
	
	
	
	-- local absu_work_logic = get(pkp_fail_left) + get(pkp_fail_right) + get(mgv_contr_fail) < 2
	-- absu_work_logic = absu_work_logic and bool2int(get(pressure_ind_1) < 100) + bool2int(get(pressure_ind_2) < 100) + bool2int(get(pressure_ind_3) < 100) < 2
	
	-- local ra56_rud_on = get(absu_ra1_yaw_fail)+get(absu_ra2_yaw_fail)+get(absu_ra3_yaw_fail)==0

	-- local ra56_ail_on = get(absu_ra1_roll_fail)+get(absu_ra2_roll_fail)+get(absu_ra3_roll_fail)==0
	
	-- local ra56_elev_on = get(absu_ra1_pitch_fail)+get(absu_ra2_pitch_fail)+get(absu_ra3_pitch_fail)==0
	
	local chan_1_work = get(absu_roll_mode)>0
	local chan_2_work = get(absu_pitch_mode)>0

		
	-- absu_work_logic = absu_work_logic and (ra56_rud_on and ra56_ail_on and ra56_elev_on)
	-- absu_work_logic = absu_work_logic and chan_1_work and chan_2_work
	-- absu_work_logic = absu_work_logic and get(sau_stu_on) == 1 and get(tks_fail_left) + get(tks_fail_right) == 0
	-- absu_work_logic = absu_work_logic and stu_test_1_cntr < 0.5
	-- absu_work_logic = absu_work_logic and get(absu_damp_roll_fail) == 0 and get(absu_damp_pitch_fail) == 0 and get(absu_damp_yaw_fail) == 0
	-- absu_work_logic = absu_work_logic and get(absu_contr_roll_fail) == 0 and get(absu_contr_pitch_fail) == 0
	-- if AT_mode > 1 then
		-- absu_work_logic = absu_work_logic and at_off == 0 and stu_test_2_cntr < 10 and get(absu_at1_fail) == 0 and get(absu_at2_fail) == 0
	-- end
	local absu_work_brt = get(work_state)
	
	
	
	absu_work_brt = math.max(absu_work_brt * lamps_brt * day_night_eng, 0) 
	set(absu_work, absu_work_brt)
	
	
	-- eng panel lamps
	local test_btn_eng = get(lamp_test_eng) * math.max((get(bus27_volt_right) - 10) / 18.5, 0) * day_night_eng
	
	local ra56_roll_fail_1_brt = math.max(bool2int(absu_svk_tbl.ra1_roll_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) * (1 - get(lamp_4))
	set(ra56_roll_fail_1, ra56_roll_fail_1_brt)
	
	local ra56_roll_fail_2_brt = math.max(bool2int(absu_svk_tbl.ra2_roll_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_roll_fail_2, ra56_roll_fail_2_brt)
	
	local ra56_roll_fail_3_brt = math.max(bool2int(absu_svk_tbl.ra3_roll_fail == 1 ) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_roll_fail_3, ra56_roll_fail_3_brt)
	
	
	local ra56_pitch_fail_1_brt = math.max(bool2int(absu_svk_tbl.ra1_pitch_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_pitch_fail_1, ra56_pitch_fail_1_brt)
	
	local ra56_pitch_fail_2_brt = math.max(bool2int(absu_svk_tbl.ra2_pitch_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_pitch_fail_2, ra56_pitch_fail_2_brt)
	
	local ra56_pitch_fail_3_brt = math.max(bool2int(absu_svk_tbl.ra3_pitch_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_pitch_fail_3, ra56_pitch_fail_3_brt)
	
	
	local ra56_course_fail_1_brt = math.max(bool2int(absu_svk_tbl.ra1_yaw_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_course_fail_1, ra56_course_fail_1_brt)
	
	local ra56_course_fail_2_brt = math.max(bool2int(absu_svk_tbl.ra2_yaw_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_course_fail_2, ra56_course_fail_2_brt)
	
	local ra56_course_fail_3_brt = math.max(bool2int(absu_svk_tbl.ra3_yaw_fail == 1) * lamps_brt * day_night_eng * power, test_btn_eng) 
	set(ra56_course_fail_3, ra56_course_fail_3_brt)
	
	local nvu_rez_brt =  test_btn_eng
	set(nvu_rez,nvu_rez_brt)
	
	

end




function update()

	buttons()
	switchers()
	caps()
	lamps()
	gauges()
	-- if get(ismaster) ~= 1 then
		-- --lamps()

	-- end

	
	
	passed = get(frame_time)
	start_timer = start_timer + passed
	
	if notLoaded and start_timer > 0.3 then
		sw_reset()
	end

end









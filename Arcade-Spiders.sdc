derive_pll_clocks
derive_clock_uncertainty

# core specific constraints

# Analog sound model (rtl/sound/spiders_sound.v and the snd_* blocks inside it).
# Every register in that hierarchy changes only on the model's clock enable,
# one clk_sys period in 64, so the arithmetic between two of its registers has
# 64 periods to settle. 16 are allowed here. See "TIMING RULE" in spiders_sound.v.
set snd_model [get_registers {*|spiders_sound:analog|*}]
set_multicycle_path -setup -from $snd_model -to $snd_model 16
set_multicycle_path -hold  -from $snd_model -to $snd_model 15

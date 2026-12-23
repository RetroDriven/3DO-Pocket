# The two system PLL outputs are related, as are the two video PLL outputs.
# Independent APF, system, video and audio domains.
set_clock_groups -asynchronous -group [get_clocks {bridge_spiclk}] -group [get_clocks {clk_74a}] -group [get_clocks {clk_74b}] -group [get_clocks {*|sys_pll|*}] -group [get_clocks {*|vid_pll|*}] -group [get_clocks {*|audio_pll|*}]
derive_clock_uncertainty

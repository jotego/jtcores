set_false_path -from [get_keepers {*|jtcps3_keyload:u_keyload|cps3_key1[*]}]
set_false_path -from [get_keepers {*|jtcps3_keyload:u_keyload|cps3_key2[*]}]

# QSPI download data is captured in the QSCK domain and consumed after the
# rclk3 toggle is synchronized into clk_sys. Exclude the CDC data/control edge
# reported between data_io's QSCK receiver and DATA_OUT block.
set_false_path -from [get_keepers {*|data_io:u_datain|data_w3[*]}] -to [get_keepers {*|data_io:u_datain|ioctl_dout[*]}]
set_false_path -from [get_keepers {*|data_io:u_datain|rclk3}] -to [get_keepers {*|data_io:u_datain|DATA_OUT.rclk3D}]

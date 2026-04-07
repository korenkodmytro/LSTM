library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.fxp_pkg.all;

entity lstm_cell is
  generic(
    N_IN : integer := 8;
    N_HID : integer := 4;
    ADDR_WIDTH : integer := 8
  );
  port(
    clk : in  std_logic;
    rst : in  std_logic;
    state_clr : in std_logic;
    valid_in : in  std_logic;
    x_t : in  fxp_vector(0 to N_IN-1);
    h_prev : in  fxp_vector(0 to N_HID-1);
    cfg_we : in  std_logic;
    cfg_bank : in  unsigned(4 downto 0);
    cfg_addr : in  unsigned(ADDR_WIDTH-1 downto 0);
    cfg_data : in  fxp;
    busy : out std_logic;
    valid_out : out std_logic;
    y_t : out fxp;
    c_t : out fxp
  );
end entity;

architecture rtl of lstm_cell is
  function max_int(a : integer; b : integer) return integer is
  begin
    if a > b then
      return a;
    else
      return b;
    end if;
  end function;

  constant LOOP_MAX : integer := max_int(N_IN, N_HID);

  type state_t is (
    S_IDLE,
    S_INIT,
    S_ACCUM_X,
    S_ACCUM_H,
    S_LATCH_RAW,
    S_WAIT_ACT,
    S_CALC_C,
    S_PREP_O,
    S_WAIT_O,
    S_WRITEBACK
  );

  signal st : state_t := S_IDLE;

  signal Wz_mem : fxp_vector(0 to N_IN-1) := (others => fxp_zero);
  signal Wi_mem : fxp_vector(0 to N_IN-1) := (others => fxp_zero);
  signal Wf_mem : fxp_vector(0 to N_IN-1) := (others => fxp_zero);
  signal Wo_mem : fxp_vector(0 to N_IN-1) := (others => fxp_zero);

  signal Rz_mem : fxp_vector(0 to N_HID-1) := (others => fxp_zero);
  signal Ri_mem : fxp_vector(0 to N_HID-1) := (others => fxp_zero);
  signal Rf_mem : fxp_vector(0 to N_HID-1) := (others => fxp_zero);
  signal Ro_mem : fxp_vector(0 to N_HID-1) := (others => fxp_zero);

  signal bz_reg, bi_reg, bf_reg, bo_reg : fxp := fxp_zero;
  signal pi_reg, pf_reg, po_reg : fxp := fxp_zero;

  signal x_buf : fxp_vector(0 to N_IN-1) := (others => fxp_zero);
  signal h_buf : fxp_vector(0 to N_HID-1) := (others => fxp_zero);

  signal y_reg : fxp := fxp_zero;
  signal c_reg : fxp := fxp_zero;

  signal acc_z : fxp := fxp_zero;
  signal acc_i : fxp := fxp_zero;
  signal acc_f : fxp := fxp_zero;
  signal acc_o : fxp := fxp_zero;

  signal idx : integer range 0 to LOOP_MAX := 0;

  signal z_raw : fxp := fxp_zero;
  signal i_raw : fxp := fxp_zero;
  signal f_raw : fxp := fxp_zero;
  signal o_raw : fxp := fxp_zero;

  signal z_act : fxp := fxp_zero;
  signal i_act : fxp := fxp_zero;
  signal f_act : fxp := fxp_zero;
  signal o_act : fxp := fxp_zero;
  signal tc_act : fxp := fxp_zero;

  signal c_new : fxp := fxp_zero;
  signal o_in : fxp := fxp_zero;
  signal y_new : fxp := fxp_zero;

  signal valid_out_r : std_logic := '0';

begin
  u_tanh_z : entity work.tanh_via_sigmoid
    port map(
      x => z_raw,
      y => z_act
    );

  u_sig_i : entity work.sigmoid_pwl
    port map(
      x => i_raw,
      y => i_act
    );

  u_sig_f : entity work.sigmoid_pwl
    port map(
      x => f_raw,
      y => f_act
    );

  u_sig_o : entity work.sigmoid_pwl
    port map(
      x => o_in,
      y => o_act
    );

  u_tanh_c : entity work.tanh_via_sigmoid
    port map(
      x => c_new,
      y => tc_act
    );

  busy      <= '1' when st /= S_IDLE else '0';
  valid_out <= valid_out_r;
  y_t       <= y_reg;
  c_t       <= c_reg;

  cfg_proc : process(clk)
    variable a : integer;
  begin
    if rising_edge(clk) then
      if cfg_we = '1' then
        a := to_integer(cfg_addr);

        case to_integer(cfg_bank) is
          when 0 =>
            if a < N_IN then Wz_mem(a) <= cfg_data; end if;
          when 1 =>
            if a < N_IN then Wi_mem(a) <= cfg_data; end if;
          when 2 =>
            if a < N_IN then Wf_mem(a) <= cfg_data; end if;
          when 3 =>
            if a < N_IN then Wo_mem(a) <= cfg_data; end if;

          when 4 =>
            if a < N_HID then Rz_mem(a) <= cfg_data; end if;
          when 5 =>
            if a < N_HID then Ri_mem(a) <= cfg_data; end if;
          when 6 =>
            if a < N_HID then Rf_mem(a) <= cfg_data; end if;
          when 7 =>
            if a < N_HID then Ro_mem(a) <= cfg_data; end if;

          when 8 => if a = 0 then bz_reg <= cfg_data; end if;
          when 9 => if a = 0 then bi_reg <= cfg_data; end if;
          when 10 => if a = 0 then bf_reg <= cfg_data; end if;
          when 11 => if a = 0 then bo_reg <= cfg_data; end if;

          when 12 => if a = 0 then pi_reg <= cfg_data; end if;
          when 13 => if a = 0 then pf_reg <= cfg_data; end if;
          when 14 => if a = 0 then po_reg <= cfg_data; end if;

          when others =>
            null;
        end case;
      end if;
    end if;
  end process;

  main_proc : process(clk)
    variable mul_z : fxp;
    variable mul_i : fxp;
    variable mul_f : fxp;
    variable mul_o : fxp;
    variable k : integer;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        st <= S_IDLE;
        idx <= 0;
        acc_z <= fxp_zero;
        acc_i <= fxp_zero;
        acc_f <= fxp_zero;
        acc_o <= fxp_zero;
        z_raw <= fxp_zero;
        i_raw <= fxp_zero;
        f_raw <= fxp_zero;
        o_raw <= fxp_zero;
        c_new <= fxp_zero;
        o_in <= fxp_zero;
        y_new <= fxp_zero;
        y_reg <= fxp_zero;
        c_reg <= fxp_zero;
        valid_out_r <= '0';
        x_buf <= (others => fxp_zero);
        h_buf <= (others => fxp_zero);

      else
        valid_out_r <= '0';

        if state_clr = '1' and st = S_IDLE then
          y_reg <= fxp_zero;
          c_reg <= fxp_zero;
        end if;

        case st is

          when S_IDLE =>
            if valid_in = '1' then
              x_buf <= x_t;
              h_buf <= h_prev;
              st <= S_INIT;
            end if;

          when S_INIT =>
            acc_z <= bz_reg;

            acc_i <= fxp_add(
                       bi_reg,
                       fxp_mul(pi_reg, c_reg)
                     );

            acc_f <= fxp_add(
                       bf_reg,
                       fxp_mul(pf_reg, c_reg)
                     );

            acc_o <= bo_reg;

            idx <= 0;
            st <= S_ACCUM_X;

          when S_ACCUM_X =>
            k := idx;

            mul_z := fxp_mul(Wz_mem(k), x_buf(k));
            mul_i := fxp_mul(Wi_mem(k), x_buf(k));
            mul_f := fxp_mul(Wf_mem(k), x_buf(k));
            mul_o := fxp_mul(Wo_mem(k), x_buf(k));

            acc_z <= fxp_add(acc_z, mul_z);
            acc_i <= fxp_add(acc_i, mul_i);
            acc_f <= fxp_add(acc_f, mul_f);
            acc_o <= fxp_add(acc_o, mul_o);

            if idx = N_IN-1 then
              idx <= 0;
              st <= S_ACCUM_H;
            else
              idx <= idx + 1;
            end if;

          when S_ACCUM_H =>
            k := idx;

            mul_z := fxp_mul(Rz_mem(k), h_buf(k));
            mul_i := fxp_mul(Ri_mem(k), h_buf(k));
            mul_f := fxp_mul(Rf_mem(k), h_buf(k));
            mul_o := fxp_mul(Ro_mem(k), h_buf(k));

            acc_z <= fxp_add(acc_z, mul_z);
            acc_i <= fxp_add(acc_i, mul_i);
            acc_f <= fxp_add(acc_f, mul_f);
            acc_o <= fxp_add(acc_o, mul_o);

            if idx = N_HID-1 then
              st <= S_LATCH_RAW;
            else
              idx <= idx + 1;
            end if;

          when S_LATCH_RAW =>
            z_raw <= acc_z;
            i_raw <= acc_i;
            f_raw <= acc_f;
            o_raw <= acc_o;
            st <= S_WAIT_ACT;

          when S_WAIT_ACT =>
            st <= S_CALC_C;

          when S_CALC_C =>
            c_new <= fxp_add(
                       fxp_mul(z_act, i_act),
                       fxp_mul(c_reg, f_act)
                     );
            st <= S_PREP_O;

          when S_PREP_O =>
            o_in <= fxp_add(o_raw, fxp_mul(po_reg, c_new));
            st <= S_WAIT_O;

          when S_WAIT_O =>
            y_new <= fxp_mul(tc_act, o_act);
            st <= S_WRITEBACK;

          when S_WRITEBACK =>
            y_reg <= y_new;
            c_reg <= c_new;
            valid_out_r <= '1';
            st <= S_IDLE;

          when others =>
            st <= S_IDLE;

        end case;
      end if;
    end if;
  end process;

end architecture;

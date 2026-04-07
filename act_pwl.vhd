library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.fxp_pkg.all;

entity sigmoid_pwl is
  port(
    x : in  fxp;
    y : out fxp
  );
end entity;

architecture rtl of sigmoid_pwl is
  constant X1 : fxp := to_fxp_real(1.0);
  constant X2 : fxp := to_fxp_real(2.5);
  constant X3 : fxp := to_fxp_real(4.0);

  constant K0 : fxp := to_fxp_real(0.234);
  constant B0 : fxp := to_fxp_real(0.500);

  constant K1 : fxp := to_fxp_real(0.129);
  constant B1 : fxp := to_fxp_real(0.605);

  constant K2 : fxp := to_fxp_real(0.234);
  constant B2 : fxp := to_fxp_real(0.500);

  constant K3 : fxp := to_fxp_real(0.009);
  constant B3 : fxp := to_fxp_real(0.946);

  function sat01(a : fxp) return fxp is
  begin
    if a < fxp_zero then
      return fxp_zero;
    elsif a > fxp_one then
      return fxp_one;
    else
      return a;
    end if;
  end;
begin
  process(x)
    variable x0 : fxp;
    variable k : fxp;
    variable b : fxp;
    variable f : fxp;
    variable fx : fxp;
  begin
    x0 := fxp_abs(x);

    if x0 < X1 then
      k := K0; b := B0;
    elsif x0 < X2 then
      k := K1; b := B1;
    elsif x0 < X3 then
      k := K2; b := B2;
    else
      k := K3; b := B3;
    end if;

    f := fxp_add(fxp_mul(k, x0), b);
    f := sat01(f);

    if x(FXP_W-1)='1' then
      fx := fxp_sub(fxp_one, f);
    else
      fx := f;
    end if;

    y <= sat01(fx);
  end process;
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.fxp_pkg.all;

entity tanh_via_sigmoid is
  port(
    x : in  fxp;
    y : out fxp
  );
end entity;

architecture rtl of tanh_via_sigmoid is
  signal x2 : fxp;
  signal s : fxp;
begin
  x2 <= shift_left(x, 1);

  u_sig: entity work.sigmoid_pwl
    port map(x => x2, y => s);

  process(s)
    variable two_s : fxp;
    variable tmp : fxp;
  begin
    two_s := shift_left(s, 1);
    tmp := fxp_sub(two_s, fxp_one);
    y <= tmp;
  end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package fxp_pkg is
  constant FXP_W : integer := 16;
  constant FXP_F : integer := 7;

  subtype fxp is signed(FXP_W-1 downto 0);
  type fxp_vector is array(natural range <>) of fxp;
  type fxp_matrix is array(natural range <>, natural range <>) of fxp;

  function to_fxp_real(r : real) return fxp;
  function sat(x : signed; W : integer) return signed;
  function sat_fxp(x : signed) return fxp;

  function fxp_add(a,b : fxp) return fxp;
  function fxp_sub(a,b : fxp) return fxp;
  function fxp_mul(a,b : fxp) return fxp;
  function fxp_abs(a : fxp) return fxp;

  function fxp_one return fxp;
  function fxp_zero return fxp;
end package;

package body fxp_pkg is
  function to_fxp_real(r : real) return fxp is
    variable tmp : integer;
  begin
    tmp := integer(r * real(2**FXP_F));
    return to_signed(tmp, FXP_W);
  end;

  function sat(x : signed; W : integer) return signed is
    variable y : signed(W-1 downto 0);
    variable maxv : signed(x'length-1 downto 0);
    variable minv : signed(x'length-1 downto 0);
  begin
    maxv := to_signed(2**(W-1)-1, x'length);
    minv := to_signed(-2**(W-1), x'length);

    if x > maxv then
      y := to_signed(2**(W-1)-1, W);
    elsif x < minv then
      y := to_signed(-2**(W-1), W);
    else
      y := resize(x, W);
    end if;
    return y;
  end;

  function sat_fxp(x : signed) return fxp is
  begin
    return fxp(sat(x, FXP_W));
  end;

  function fxp_add(a,b : fxp) return fxp is
    variable s : signed(FXP_W downto 0);
  begin
    s := resize(a, FXP_W+1) + resize(b, FXP_W+1);
    return sat_fxp(s);
  end;

  function fxp_sub(a,b : fxp) return fxp is
    variable s : signed(FXP_W downto 0);
  begin
    s := resize(a, FXP_W+1) - resize(b, FXP_W+1);
    return sat_fxp(s);
  end;

  function fxp_mul(a,b : fxp) return fxp is
    variable a32 : signed(31 downto 0);
    variable b32 : signed(31 downto 0);
    variable p64 : signed(63 downto 0);
    variable scaled : signed(63 downto 0);
  begin
    a32 := resize(a, 32);
    b32 := resize(b, 32);
    p64 := a32 * b32;
    scaled := shift_right(p64, FXP_F);
    return sat_fxp(scaled);
  end;

  function fxp_abs(a : fxp) return fxp is
  begin
    if a(FXP_W-1)='1' then
      return fxp(-a);
    else
      return a;
    end if;
  end;

  function fxp_one return fxp is
  begin
    return to_signed(2**FXP_F, FXP_W);
  end;

  function fxp_zero return fxp is
  begin
    return to_signed(0, FXP_W);
  end;
end package body;

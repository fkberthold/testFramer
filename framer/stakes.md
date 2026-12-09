# Stakes: what matters most in this system. Type one per line, any time.
# Every line that doesn't start with # counts as [user]. Recon rereads this file.
Every pricing, yield, duration and annuity function has a test that checks its value against Excel's function or a standard closed form.
Round trips hold: price to yield and back, par to zero and back, NPV to IRR, and rate conversions.
Edge cases like zero and negative rates, perpetuities, immediate-start annuities, zero-coupon bonds and settlement on a coupon date give a clear answer or a clear error, never a wrong number.
Every decision path in the core math is checked by a test that would fail if it went the other way.

/*
 * C++23 standard library compatibility module regression test.
 * Verifies both global and std namespace exports.
 */
import std.compat;

int main()
{
    int failures = 0;

    volatile double x = 4.0;
    volatile double y = 0.5;

    if (!(::fabs(::sqrt(x) - 2.0) < 1e-12))
        ++failures;

    if (!(std::fabs(std::sqrt(x) - 2.0) < 1e-12))
        ++failures;

    if (!(::fabs(::sin(y) -
                 0.479425538604203) < 1e-12))
        ++failures;

    if (!(std::fabs(std::sin(y) -
                    0.479425538604203) < 1e-12))
        ++failures;

    if (::strlen("CPU32") != 5)
        ++failures;

    if (std::strlen("m68k") != 4)
        ++failures;

    ::printf("C++23 std.compat: %d failure(s)\n", failures);

    return failures;
}

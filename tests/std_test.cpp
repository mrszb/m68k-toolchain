/*
 * C++23 standard library module regression test.
 * Runs bare metal on the emulated m68k CPU.
 */
import std;

int main()
{
    int failures = 0;

    // Containers, dynamic allocation and algorithms.
    std::vector<int> values{5, 3, 1, 4, 2};
    std::sort(values.begin(), values.end());

    for (unsigned i = 0; i < values.size(); ++i)
        if (values[i] != static_cast<int>(i + 1))
            ++failures;

    // String support.
    std::string text = "m68k";
    text += "-cpu32";

    if (text != "m68k-cpu32")
        ++failures;

    // Volatile inputs prevent compile-time math evaluation.
    volatile double x = 4.0;
    volatile double y = 0.5;

    if (!(std::fabs(std::sqrt(x) - 2.0) < 1e-12))
        ++failures;

    if (!(std::fabs(std::sin(y) -
                    0.479425538604203) < 1e-12))
        ++failures;

    std::printf("C++23 std: %d failure(s)\n", failures);

    return failures;
}

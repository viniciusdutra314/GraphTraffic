This is a Julia 1.13 package for simulating traffic in a network, the
traffic model is based on this [paper](https://www.researchgate.net/publication/258386606_Traffic_Dynamics_on_Complex_Networks_A_Survey) and on this
[undergrade final thesis](https://bdta.abcd.usp.br/item/003317172).
In theory AGENTS.md is indeed for agents to read but this is specifically is also
for a human to read (it's was written by a human btw), this is the set of 
what i judge to be good practices and code styling for the project.

This is a default Julia project, the famous `Project.toml` / `Manifest.toml` deal
orchestred by `Pkg`

## CI

There's a CI configured for github actions, it should test the package for 
Windows x86-64, Mac Apple Silicon and Linux x86-64/ARM64. 

## Comments and docstrings

Add comments or docstrings only when the user explicitly requests them.
Prefer clear names and straightforward code. If a non-obvious invariant or
implementation detail needs explanation, flag it in the review summary so
the maintainer can decide whether to document it.

Preserve existing comments and docstrings unless the task calls for changing
them. Use the paper as the reference for model semantics and avoid duplicating
its explanations in the implementation.

## Examples

When explicitly told to create examples, put standalone examples of the public API in `examples/`. Write each
example for someone reading the file to learn how to use the package. Include the
imports and setup needed to run it directly.

The test runner executes these same files. Use `@assert` to show expected results
or meaningful properties so readers can see what should happen and the test
suite can catch changes in behavior. Don't print things on the screen or do 
any thing interactive in the examples.  

For example, a date arithmetic example might show how adding a day handles a
leap year:

```julia
using Dates

day = Date(2024, 2, 28)

@assert day + Day(1) == Date(2024, 2, 29) #leap year
@assert day + Day(2) == Date(2024, 3, 1)
```

## Error Handling
The program should always throw exceptions / asserts in case of error, never silently ignore
errors. Inputs should always be validated through exceptions, the so called "idiomatic" way
of raising exception is this:
```julia
expected_condition || throw(ExceptionType(args))
```
which is equivalent to `!expected_condition && throw(ExceptionType(args))`, but never make this way! this is
counter intuitive because it's needed to write the negate of what you actually care about

## Control Flow

Use explicit `if` blocks for conditional actions, early `return`, `continue`,
and `break`. Use `&&` and `||` to combine boolean conditions. For exception
guards, use `expected_condition || throw(ExceptionType(args))`.

```julia
if isempty(messages)
    return nothing
end
```

## Typing
Always annotate function arguments/*returns*, struct fields etc with types, polymorphism will be done explicitly
via Subtyping and defining some informal interface, make always type stable functions. 

## Unit Testing
- Use small, concrete inputs with expected results that a reviewer can verify
  by hand. Write expected values as literals. Derive them independently of
  the implementation under test.
- Use a table and a loop when cases share the same setup and assertion.
  Comment each row to explain what it checks and why the expected value follows.

```julia
using Test

@testset "Geometric mean" begin
    cases = [
        # a, b, expected
        (4,  9, 6.0),  # 4 × 9 = 36 and 6² = 36. The arithmetic mean would be 6.5.
        (9,  4, 6.0),  # Swapping the inputs leaves the result unchanged.
        (7,  7, 7.0),  # Equal inputs give that same value because 7 × 7 = 7².
        (1, 16, 4.0),  # 1 × 16 = 16 and 4² = 16. The result is between the inputs.
        (0,  9, 0.0),  # A zero input makes the product and the result zero.
    ]

    for (a, b, expected) in cases
        @testset "a=$a, b=$b" begin
            @test geometric_mean(a, b) ≈ expected
        end
    end
end
```
## Property-based tests

Use Supposition.jl as a test-only dependency for mathematical invariants
that should hold across many valid inputs.

Write one named `@check` per property. Keep the generator small and the
expected result easy to verify by inspection. Derive the expected result
from the model, a closed-form formula, or an independent reference
implementation. 

For example, distances on a path graph are `abs(i - j)`:

```julia
using Graphs: path_graph
using LibGraphTraffic: Topology, distances
using Supposition: @check, Data

@check function path_distances(n = Data.Integers(2, 20))
    actual = distances(Topology(path_graph(n)))
    expected = [abs(i - j) for i in 1:n, j in 1:n]
    return actual == expected
end
```

### Testing exceptions

- Whenever a test expects an exception, check both its type and its expected
  message. Write the message directly in the test so a reviewer can see why
  the operation should fail and a wording change appears as a test failure.
- For input validation, keep the other inputs valid so each test exercises
  one failure condition.
- Use an exception instance when comparing its fields checks the full
  message. To check the rendered message, use the three-argument form of
  `@test_throws` with the expected type and a pattern that matches the whole
  message. If the message contains variable details, match those explicitly
  in the pattern.

```julia
@testset "Visibility expectation input errors" begin
    graph = complete_graph(3)
    @test_throws UndefKeywordError r"\AUndefKeywordError: keyword argument `target` not assigned\z" expected_limited_visibility_route_length(
        graph; visibility_radius=1,
    )
    @test_throws ArgumentError("visibility_radius must be nonnegative") expected_limited_visibility_route_length(
        graph; target=1, visibility_radius=-1,
    )
end
```

### Simple reference implementations

- When production code is complex for performance reasons, a small, direct
  implementation can serve as a test oracle. Use this approach when the
  reference is easy to verify by inspection and implements the same behavior
  through a simpler algorithm.
- Keep the reference in the test suite. Use small inputs so the reference can
  prioritize clarity over speed.
- Include cases that exercise the behavior the optimized implementation must
  preserve. Keep hand-verified examples for important boundaries.

```julia
using Test

function bubble_sort_reference(values)
    result = copy(values)
    # Each pass moves the largest remaining value to position `last`.
    # The suffix after `last` is already sorted.
    for last in length(result):-1:2
        for i in 1:(last - 1)
            if result[i] > result[i + 1]
                result[i], result[i + 1] = result[i + 1], result[i]
            end
        end
    end

    return result
end

@testset "Optimized sort agrees with the reference" begin
    cases = [
        ("empty input", Int[]),                    # No comparisons are needed.
        ("already sorted", [1, 2, 3, 4]),          # Every pair is already in order.
        ("reverse order", [4, 3, 2, 1]),           # Multiple passes are needed.
        ("duplicates and negatives", [3, -1, 3, 0, -1]), # Repeated values must survive.
    ]
    for (name, values) in cases
        @testset "$name" begin
            expected = bubble_sort_reference(values)
            @test optimized_sort(copy(values)) == expected
        end
    end
end
```
### Reference oracles
- When a well-established, actively maintained Julia library implements the
  behavior under test, prefer using it as a reference oracle to writing a
  second implementation in the test suite. Dependencies used only as oracles
  belong in the test environment.
- Check that the reference follows the same contract for the cases being
  compared. If our function extends the reference behavior, compare the
  behavior they share and use explicit expected values for our extensions.

```julia
using Test
import Graphs

@testset "Shortest hop distances agree with Graphs.jl" begin
    graph = Graphs.path_graph(5)
    # Add a shortcut so vertex 5 is two hops from vertex 1 via vertex 2.
    Graphs.add_edge!(graph, 2, 5)
    for source in (1, 3, 5)
        @testset "source=$source" begin
            expected = Graphs.gdistances(graph, source)
            @test shortest_hop_distances(graph, source) == expected
        end
    end
end
```
Stress test for `Reflect.cs` (the probe bridge): loads Meitou's real Lua sandbox and reads members that throw (`Span`, a throwing method, bad
arguments); every failure must come back as a Lua error and the sandbox must survive. Build it, copy the DLLs of an installed Meitou release next
to the output, delete `ReflectTest.deps.json` and run `dotnet ReflectTest.dll`; the last line must read `RESULT "survived"`.

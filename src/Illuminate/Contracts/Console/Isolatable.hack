namespace Illuminate\Contracts\Console;

// Laravel's marker for commands that take --isolated, so that only one
// instance runs at a time.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's marker. */
interface Isolatable {}

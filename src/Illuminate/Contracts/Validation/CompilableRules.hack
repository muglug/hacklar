namespace Illuminate\Contracts\Validation;

// The compiled rules by attribute and the wildcard attributes they came
// from, Laravel's stdClass with rules and implicitAttributes.
type CompiledRules = shape(
    'rules' => dict<string, vec<\Hacklar\Rule>>,
    'implicitAttributes' => dict<string, vec<string>>,
);

// Laravel's Illuminate\Contracts\Validation\CompilableRules.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's validation contract. */
interface CompilableRules extends \HackCompat\Validation\RuleObject {
    // Compile the object into usable rules.
    public function compile(
        string $attribute,
        mixed $value,
        mixed $data = null,
        mixed $context = null,
    ): CompiledRules;
}

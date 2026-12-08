namespace HackCompat\Validation;

// A rule object that the parser turns into its Laravel rule string, the
// way Laravel stringifies Stringable rules such as In and RequiredIf. The
// string may be empty (no rule) or hold several rules split by "|".
interface StringableRule extends RuleObject {
    public function __toString(): string;
}

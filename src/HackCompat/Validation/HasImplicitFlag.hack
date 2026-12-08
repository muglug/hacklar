namespace HackCompat\Validation;

// Laravel reads a ValidationRule's optional public $implicit property to
// decide whether it runs for missing and empty values. Hack has no dynamic
// property reads, so such a rule implements this interface instead.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's validation contract. */
interface HasImplicitFlag {
    public function implicit(): bool;
}

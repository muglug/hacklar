namespace Illuminate\Contracts\Validation;

// The data a verifier checks: the value and the number of times it may
// appear in data leaks, Laravel's ['value' => ..., 'threshold' => ...].
type UncompromisedVerifierData = shape(
    'value' => mixed,
    'threshold' => int,
);

// Laravel's Illuminate\Contracts\Validation\UncompromisedVerifier.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; tests and apps supply verifiers. */
interface UncompromisedVerifier {
    // Verify that the given data has not been compromised in data leaks.
    public function verify(UncompromisedVerifierData $data): bool;
}

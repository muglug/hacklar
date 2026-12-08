namespace Illuminate\Validation;

use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Translation\Translator;

// Builds a validator in place of the factory's default constructor call.
type ValidatorResolver = (function(
    Translator,
    dict<arraykey, mixed>,
    dict<string, RuleSet>,
    dict<string, string>,
    dict<string, string>,
): Validator);

/**
 * Laravel's validator factory: makes validators with the registered
 * extensions, replacers, fallback messages and presence verifier.
 * Extensions are typed callbacks, as Hack cannot resolve "Class@method"
 * strings or class-based extensions.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel API: applications may extend it. */
class Factory implements \Illuminate\Contracts\Validation\Factory {
    // The Presence Verifier implementation.
    protected ?PresenceVerifierInterface $verifier = null;

    // All of the custom validator extensions.
    protected dict<string, ValidatorExtension> $extensions = dict[];

    // All of the custom implicit validator extensions.
    protected dict<string, ValidatorExtension> $implicitExtensions = dict[];

    // All of the custom dependent validator extensions.
    protected dict<string, ValidatorExtension> $dependentExtensions = dict[];

    // All of the custom validator message replacers.
    protected dict<string, ValidatorReplacer> $replacers = dict[];

    // All of the fallback messages for custom rules.
    protected dict<string, string> $fallbackMessages = dict[];

    // Whether unvalidated array keys are excluded from validated data.
    protected bool $excludeUnvalidatedArrayKeys = true;

    // The Validator resolver instance.
    protected ?ValidatorResolver $resolver = null;

    // Create a new Validator factory instance.
    public function __construct(
        protected Translator $translator,
        protected ?Container $container = null,
    ) {}

    // Create a new Validator instance.
    public function make(
        dict<arraykey, mixed> $data,
        dict<string, RuleSet> $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): Validator {
        $validator = $this->resolve($data, $rules, $messages, $attributes);

        // The presence verifier is responsible for checking the unique and
        // exists data for the validator.
        $verifier = $this->verifier;
        if ($verifier is nonnull) $validator->setPresenceVerifier($verifier);

        $container = $this->container;
        if ($container is nonnull) $validator->setContainer($container);

        $validator->excludeUnvalidatedArrayKeys =
            $this->excludeUnvalidatedArrayKeys;

        $this->addExtensions($validator);

        return $validator;
    }

    // Validate the given data against the provided rules.
    public function validate(
        dict<arraykey, mixed> $data,
        dict<string, RuleSet> $rules,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $messages = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $attributes = dict[],
    ): dict<arraykey, mixed> {
        return $this->make($data, $rules, $messages, $attributes)->validate();
    }

    // Resolve a new Validator instance.
    protected function resolve(
        dict<arraykey, mixed> $data,
        dict<string, RuleSet> $rules,
        dict<string, string> $messages,
        dict<string, string> $attributes,
    ): Validator {
        $resolver = $this->resolver;
        if ($resolver is null)
            return new Validator(
                $this->translator,
                $data,
                $rules,
                $messages,
                $attributes,
            );

        return
            $resolver($this->translator, $data, $rules, $messages, $attributes);
    }

    // Add the extensions to a validator instance.
    protected function addExtensions(Validator $validator): void {
        $validator->addExtensions($this->extensions);

        // Next, we will add the implicit extensions, which are similar to
        // the required and accepted rule in that they're run even if the
        // attributes aren't in the data given to the validator.
        $validator->addImplicitExtensions($this->implicitExtensions);

        $validator->addDependentExtensions($this->dependentExtensions);

        $validator->addReplacers($this->replacers);

        $validator->setFallbackMessages($this->fallbackMessages);
    }

    // Register a custom validator extension.
    public function extend(
        string $rule,
        ValidatorExtension $extension,
        ?string $message = null,
    ): void {
        $this->extensions[$rule] = $extension;

        if ($message is nonnull && $message !== '')
            $this->fallbackMessages[\Illuminate\Support\Str::snake($rule)] =
                $message;
    }

    // Register a custom implicit validator extension.
    public function extendImplicit(
        string $rule,
        ValidatorExtension $extension,
        ?string $message = null,
    ): void {
        $this->implicitExtensions[$rule] = $extension;

        if ($message is nonnull && $message !== '')
            $this->fallbackMessages[\Illuminate\Support\Str::snake($rule)] =
                $message;
    }

    // Register a custom dependent validator extension.
    public function extendDependent(
        string $rule,
        ValidatorExtension $extension,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $message = null,
    ): void {
        $this->dependentExtensions[$rule] = $extension;

        if ($message is nonnull && $message !== '')
            $this->fallbackMessages[\Illuminate\Support\Str::snake($rule)] =
                $message;
    }

    // Register a custom validator message replacer.
    public function replacer(string $rule, ValidatorReplacer $replacer): void {
        $this->replacers[$rule] = $replacer;
    }

    // Indicate that unvalidated array keys should be included in validated
    // data when the parent array is validated.
    public function includeUnvalidatedArrayKeys(): void {
        $this->excludeUnvalidatedArrayKeys = false;
    }

    // Indicate that unvalidated array keys should be excluded from the
    // validated data, even if the parent array was validated.
    public function excludeUnvalidatedArrayKeys(): void {
        $this->excludeUnvalidatedArrayKeys = true;
    }

    // Indicate that DNS lookups should be faked.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function fakeDnsLookups(bool $value = true): void {
        Validator::fakeDnsLookups($value);
    }

    // Set the Validator instance resolver.
    public function resolver(ValidatorResolver $resolver): void {
        $this->resolver = $resolver;
    }

    // Get the Translator implementation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getTranslator(): Translator {
        return $this->translator;
    }

    // Get the Presence Verifier implementation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPresenceVerifier(): ?PresenceVerifierInterface {
        return $this->verifier;
    }

    // Set the Presence Verifier implementation.
    public function setPresenceVerifier(
        PresenceVerifierInterface $presenceVerifier,
    ): void {
        $this->verifier = $presenceVerifier;
    }

    // Get the container instance used by the validation factory.
    public function getContainer(): ?Container {
        return $this->container;
    }

    // Set the container instance used by the validation factory.
    public function setContainer(Container $container): this {
        $this->container = $container;
        return $this;
    }
}

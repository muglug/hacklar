namespace Illuminate\Contracts\Translation;

/* HAKANA_IGNORE[UnusedInterface] Laravel's contract, for application models and notifiables. */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract, for application models and notifiables. */
interface HasLocalePreference {
    // Get the preferred locale of the entity.
    public function preferredLocale(): ?string;
}

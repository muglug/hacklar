namespace Illuminate\View\Concerns;

use namespace HH\Lib\Str;
use type Illuminate\Contracts\Translation\Translator;

/**
 * Laravel's ManagesTranslations; the text is captured with output
 * buffering and translated by the container's Translator contract.
 */
trait ManagesTranslations {
    // The translation replacements for the translation being rendered.
    protected dict<arraykey, mixed> $translationReplacements = dict[];

    abstract public function getContainer(
    ): ?\Illuminate\Contracts\Container\Container;

    // Start a translation block.
    public function startTranslation(
        dict<arraykey, mixed> $replacements = dict[],
    ): void {
        \ob_start();

        $this->translationReplacements = $replacements;
    }

    // Render the current translation.
    public function renderTranslation(): string {
        $container = $this->getContainer() ??
            \Illuminate\Container\Container::getInstance();
        $translated = $container->get<Translator>()
            ->get(
                Str\trim(\ob_get_clean() as string),
                $this->translationReplacements,
            );
        return $translated is string ? $translated : '';
    }
}

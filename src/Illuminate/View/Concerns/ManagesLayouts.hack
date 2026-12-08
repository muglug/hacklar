namespace Illuminate\View\Concerns;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Support\Htmlable;
use function HackCompat\View\e;

// Section content: text, which is escaped, or HTML, which is not.
case type SectionContent = string | Htmlable;

/**
 * Laravel's ManagesLayouts. Sections are captured with output buffering,
 * as in Laravel. Laravel also stores View objects as section content and
 * renders them when the section is yielded; views render asynchronously
 * here, so content is a string (escaped) or an Htmlable (kept as HTML):
 * render a view first and pass it as an HtmlString. HHVM has no xxh128,
 * so parent placeholders hash with sha256.
 */
trait ManagesLayouts {
    // All of the finished, captured sections.
    protected dict<string, string> $sections = dict[];

    // The stack of in-progress sections.
    protected vec<string> $sectionStack = vec[];

    // The parent placeholder for the request.
    protected static dict<string, string> $parentPlaceholder = dict[];

    // The parent placeholder salt for the request.
    protected static ?string $parentPlaceholderSalt = null;

    // Start injecting content into a section.
    public function startSection(
        string $section,
        ?SectionContent $content = null,
    ): void {
        if ($content === null) {
            if (\ob_start()) {
                $this->sectionStack[] = $section;
            }
        } else {
            $this->extendSection($section, e($content));
        }
    }

    // Inject inline content into a section.
    public function inject(string $section, SectionContent $content): void {
        $this->startSection($section, $content);
    }

    // Stop injecting content into a section and return its contents.
    public function yieldSection(): string {
        if (C\is_empty($this->sectionStack)) {
            return '';
        }

        return $this->yieldContent($this->stopSection());
    }

    // Stop injecting content into a section.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function stopSection(bool $overwrite = false): string {
        $last = $this->popSection();

        if ($overwrite) {
            $this->sections[$last] = \ob_get_clean() as string;
        } else {
            $this->extendSection($last, \ob_get_clean() as string);
        }

        return $last;
    }

    // Stop injecting content into a section and append it.
    public function appendSection(): string {
        $last = $this->popSection();

        $this->sections[$last] =
            ($this->sections[$last] ?? '').(\ob_get_clean() as string);

        return $last;
    }

    private function popSection(): string {
        if (C\is_empty($this->sectionStack)) {
            throw new \InvalidArgumentException(
                'Cannot end a section without first starting one.',
            );
        }

        $last = C\lastx($this->sectionStack);
        $this->sectionStack =
            Vec\take($this->sectionStack, C\count($this->sectionStack) - 1);
        return $last;
    }

    // Append content to a given section.
    protected function extendSection(string $section, string $content): void {
        $existing = $this->sections[$section] ?? null;
        if ($existing is nonnull) {
            $content = Str\replace(
                $existing,
                static::parentPlaceholder($section),
                $content,
            );
        }

        $this->sections[$section] = $content;
    }

    // Get the string contents of a section.
    public function yieldContent(
        string $section,
        SectionContent $default = '',
    ): string {
        $sectionContent = $this->sections[$section] ?? e($default);

        $sectionContent =
            Str\replace($sectionContent, '@@parent', '--parent--holder--');

        return Str\replace(
            Str\replace(
                $sectionContent,
                static::parentPlaceholder($section),
                '',
            ),
            '--parent--holder--',
            '@parent',
        );
    }

    // Get the parent placeholder for the current request.
    public static function parentPlaceholder(string $section = ''): string {
        $placeholder = static::$parentPlaceholder[$section] ?? null;
        if ($placeholder is null) {
            $salt = static::parentPlaceholderSalt();

            $placeholder = '##parent-placeholder-'.
                (\hash('sha256', $salt.$section) as string).
                '##';
            static::$parentPlaceholder[$section] = $placeholder;
        }

        return $placeholder;
    }

    // Get the parent placeholder salt.
    protected static function parentPlaceholderSalt(): string {
        $salt = static::$parentPlaceholderSalt;
        if ($salt is null) {
            $salt = \Illuminate\Support\Str::random(40);
            static::$parentPlaceholderSalt = $salt;
        }

        return $salt;
    }

    // Check if section exists.
    public function hasSection(string $name): bool {
        return C\contains_key($this->sections, $name);
    }

    // Check if section does not exist.
    public function sectionMissing(string $name): bool {
        return !$this->hasSection($name);
    }

    // Get the contents of a section.
    public function getSection(string $name, ?string $default = null): ?string {
        return $this->getSections()[$name] ?? $default;
    }

    // Get the entire array of sections.
    public function getSections(): dict<string, string> {
        return $this->sections;
    }

    // Flush all of the sections.
    public function flushSections(): void {
        $this->sections = dict[];
        $this->sectionStack = vec[];
    }
}

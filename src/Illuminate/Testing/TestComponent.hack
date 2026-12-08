namespace Illuminate\Testing;

use namespace HH\Lib\Vec;
use type Illuminate\Testing\Assert as PHPUnit;
use type Illuminate\Testing\Constraints\{SeeInHtml, SeeInOrder};
use type Illuminate\View\Component;

/**
 * Laravel's TestComponent: a rendered component and its output. Laravel
 * forwards other calls and properties to the component with __call and
 * __get; here it is the public $component. The rendered output is passed
 * in, since rendering awaits.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class TestComponent {
    public function __construct(
        public Component $component,
        protected string $rendered,
    ) {}

    private static function escaped(
        SeeValues $value,
        bool $escape,
    ): vec<string> {
        $values = $value is string ? vec[$value] : $value;
        return
            $escape ? Vec\map($values, $v ==> \HackCompat\View\e($v)) : $values;
    }

    public function assertSee(SeeValues $value, bool $escape = true): this {
        foreach (self::escaped($value, $escape) as $item)
            PHPUnit::assertStringContainsString($item, $this->rendered);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertSeeHtml(SeeValues $value): this {
        return $this->assertSee($value, false);
    }

    public function assertSeeInOrder(
        vec<string> $values,
        bool $escape = true,
    ): this {
        PHPUnit::assertThat(
            self::escaped($values, $escape),
            new SeeInOrder($this->rendered),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertSeeHtmlInOrder(vec<string> $values): this {
        return $this->assertSeeInOrder($values, false);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertSeeText(SeeValues $value, bool $escape = true): this {
        PHPUnit::assertThat(
            self::escaped($value, $escape),
            new SeeInHtml($this->rendered),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertSeeTextInOrder(
        vec<string> $values,
        bool $escape = true,
    ): this {
        PHPUnit::assertThat(
            self::escaped($values, $escape),
            new SeeInHtml($this->rendered, true),
        );
        return $this;
    }

    public function assertDontSee(SeeValues $value, bool $escape = true): this {
        foreach (self::escaped($value, $escape) as $item)
            PHPUnit::assertStringNotContainsString($item, $this->rendered);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertDontSeeHtml(SeeValues $value): this {
        return $this->assertDontSee($value, false);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertDontSeeText(
        SeeValues $value,
        bool $escape = true,
    ): this {
        PHPUnit::assertThat(
            self::escaped($value, $escape),
            new SeeInHtml($this->rendered, false, true),
        );
        return $this;
    }

    public function __toString(): string {
        return $this->rendered;
    }
}

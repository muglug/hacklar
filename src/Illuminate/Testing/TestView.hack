namespace Illuminate\Testing;

use namespace HH\Lib\Vec;
use type Illuminate\Support\Arr;
use type Illuminate\Testing\Assert as PHPUnit;
use type Illuminate\Testing\Constraints\{SeeInHtml, SeeInOrder};
use type Illuminate\View\View;

/**
 * Laravel's TestView. Rendering and gathering the view's data await
 * here, so make() builds one from a view, where Laravel's constructor
 * renders it. Expected values that may be callbacks are case types (see
 * TestResponse); models are checked with a callback. Macros are not
 * ported.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class TestView {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected View $view,
        protected string $rendered,
        protected dict<string, mixed> $data,
    ) {}

    // Render the view and gather its data.
    public static async function make(View $view): Awaitable<TestView> {
        $rendered = await $view->render();
        return new TestView($view, $rendered, await $view->gatherData());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertViewHas(
        ExpectedKeys $key,
        ExpectedValue $value = null,
    ): this {
        if (!($key is string)) return $this->assertViewHasAll($key);
        if ($value is null) {
            PHPUnit::assertTrue(Arr::has($this->data, $key));
        } else if (
            $value is bool ||
            $value is int ||
            $value is float ||
            $value is string ||
            $value is KeyedContainer<_, _>
        ) {
            PHPUnit::assertEquals($value, Arr::get($this->data, $key));
        } else {
            PHPUnit::assertTrue($value(Arr::get($this->data, $key)));
        }
        return $this;
    }

    public function assertViewHasAll(
        KeyedContainer<arraykey, ExpectedValue> $bindings,
    ): this {
        foreach ($bindings as $key => $value) {
            if ($key is int) $this->assertViewHas((string)($value as arraykey));
            else $this->assertViewHas($key, $value);
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertViewMissing(string $key): this {
        PHPUnit::assertFalse(Arr::has($this->data, $key));
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertViewEmpty(): this {
        PHPUnit::assertEmpty($this->rendered);
        return $this;
    }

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

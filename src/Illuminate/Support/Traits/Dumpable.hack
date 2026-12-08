namespace Illuminate\Support\Traits;

// Laravel's Dumpable. VarDumper is not ported, so dump() writes this
// instance and the arguments with var_dump, and dd() calls the class's
// dump(), which classes override to dump their value, then exits.
trait Dumpable {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public function dd(mixed ...$args): noreturn {
        $this->dump(...$args);
        exit(1);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dump(mixed ...$args): this {
        \var_dump($this);
        foreach ($args as $arg)
            \var_dump($arg);
        return $this;
    }
}

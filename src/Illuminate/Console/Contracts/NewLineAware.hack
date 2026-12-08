namespace Illuminate\Console\Contracts;

// Output that counts the trailing new lines it has written.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications supply their own implementations. */
interface NewLineAware {
    // How many trailing newlines were written.
    public function newLinesWritten(): int;

    // Whether a newline has already been written.
    public function newLineWritten(): bool;
}

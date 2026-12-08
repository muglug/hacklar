namespace HackCompat\Mime;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Mime\Header\{
    AbstractHeader,
    IdentificationHeader,
    ParameterizedHeader,
    UnstructuredHeader,
};

/**
 * Symfony Mime's Headers: an ordered list of header lines. Names compare
 * case-insensitively. An Email keeps its addresses, subject and priority in
 * their own fields; its Headers hold the other headers.
 */
final class Headers {
    private vec<AbstractHeader> $headers = vec[];

    public function __construct(AbstractHeader ...$headers) {
        foreach ($headers as $header)
            $this->add($header);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the headers. */
    public function add(AbstractHeader $header): this {
        $this->headers[] = $header;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the headers. */
    public function addTextHeader(string $name, string $value): this {
        return $this->add(new UnstructuredHeader($name, $value));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the headers. */
    public function addIdHeader(string $name, Header\HeaderIds $ids): this {
        return $this->add(new IdentificationHeader($name, $ids));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the headers. */
    public function addParameterizedHeader(
        string $name,
        string $value,
        dict<string, string> $parameters = dict[],
    ): this {
        return $this->add(new ParameterizedHeader($name, $value, $parameters));
    }

    // Symfony's addHeader() picks the header class from the name; every
    // header added this way here is unstructured.
    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the headers. */
    public function addHeader(string $name, string $value): this {
        return $this->addTextHeader($name, $value);
    }

    public function has(string $name): bool {
        return $this->get($name) is nonnull;
    }

    public function get(string $name): ?AbstractHeader {
        $key = Str\lowercase($name);
        return C\find(
            $this->headers,
            $header ==> Str\lowercase($header->getName()) === $key,
        );
    }

    // Every header.
    public function all(): vec<AbstractHeader> {
        return $this->headers;
    }

    public function getHeaderBody(string $name): ?string {
        $header = $this->get($name);
        if ($header is ParameterizedHeader) return $header->getValue();
        return $header?->getBodyAsString();
    }

    public function getHeaderParameter(
        string $name,
        string $parameter,
    ): ?string {
        $header = $this->get($name);
        return $header is ParameterizedHeader
            ? $header->getParameter($parameter)
            : null;
    }

    // Each header as its wire line.
    public function toArray(): vec<string> {
        return Vec\map($this->headers, $header ==> $header->toString());
    }

    public function toString(): string {
        return Str\join(Vec\map($this->toArray(), $line ==> $line."\r\n"), '');
    }
}

namespace Illuminate\Pagination;

type UrlWindowRanges = shape(
    'first' => ?dict<int, string>,
    'slider' => ?dict<int, string>,
    'last' => ?dict<int, string>,
);

final class UrlWindow<TItem> {
    public function __construct(
        private LengthAwarePaginator<TItem> $paginator,
    ) {}

    public static function make<T>(
        LengthAwarePaginator<T> $paginator,
    ): UrlWindowRanges {
        return (new UrlWindow<T>($paginator))->get();
    }

    public function get(): UrlWindowRanges {
        $onEachSide = $this->paginator->onEachSide;
        if ($this->lastPage() < $onEachSide * 2 + 8)
            return $this->getSmallSlider();
        return $this->getUrlSlider($onEachSide);
    }

    protected function getSmallSlider(): UrlWindowRanges {
        return shape(
            'first' => $this->paginator->getUrlRange(1, $this->lastPage()),
            'slider' => null,
            'last' => null,
        );
    }

    protected function getUrlSlider(int $onEachSide): UrlWindowRanges {
        if (!$this->hasPages())
            return shape('first' => null, 'slider' => null, 'last' => null);

        $window = $onEachSide + 4;
        if ($this->currentPage() <= $window)
            return $this->getSliderTooCloseToBeginning($window, $onEachSide);
        if ($this->currentPage() > $this->lastPage() - $window)
            return $this->getSliderTooCloseToEnding($window, $onEachSide);
        return $this->getFullSlider($onEachSide);
    }

    protected function getSliderTooCloseToBeginning(
        int $window,
        int $onEachSide,
    ): UrlWindowRanges {
        return shape(
            'first' => $this->paginator->getUrlRange(1, $window + $onEachSide),
            'slider' => null,
            'last' => $this->getFinish(),
        );
    }

    protected function getSliderTooCloseToEnding(
        int $window,
        int $onEachSide,
    ): UrlWindowRanges {
        return shape(
            'first' => $this->getStart(),
            'slider' => null,
            'last' => $this->paginator->getUrlRange(
                $this->lastPage() - ($window + $onEachSide - 1),
                $this->lastPage(),
            ),
        );
    }

    protected function getFullSlider(int $onEachSide): UrlWindowRanges {
        return shape(
            'first' => $this->getStart(),
            'slider' => $this->getAdjacentUrlRange($onEachSide),
            'last' => $this->getFinish(),
        );
    }

    public function getAdjacentUrlRange(int $onEachSide): dict<int, string> {
        $page = $this->currentPage();
        return $this->paginator
            ->getUrlRange($page - $onEachSide, $page + $onEachSide);
    }

    public function getStart(): dict<int, string> {
        return $this->paginator->getUrlRange(1, 2);
    }

    public function getFinish(): dict<int, string> {
        return $this->paginator
            ->getUrlRange($this->lastPage() - 1, $this->lastPage());
    }

    public function hasPages(): bool {
        return $this->lastPage() > 1;
    }

    protected function currentPage(): int {
        return $this->paginator->currentPage();
    }

    protected function lastPage(): int {
        return $this->paginator->lastPage();
    }
}

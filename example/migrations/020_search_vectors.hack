namespace App\Migrations;
use namespace Lara;
function m_020_search_vectors(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_search_vectors (index_id CHAR(64) NOT NULL, record_id VARCHAR(190) NOT NULL, embedding MEDIUMTEXT NOT NULL, PRIMARY KEY (index_id,record_id))',
    )];
}

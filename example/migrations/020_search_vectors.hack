namespace App\Migrations;
use namespace Hacklar;
function m_020_search_vectors(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_search_vectors (index_id CHAR(64) NOT NULL, record_id VARCHAR(190) NOT NULL, embedding MEDIUMTEXT NOT NULL, PRIMARY KEY (index_id,record_id))',
    )];
}

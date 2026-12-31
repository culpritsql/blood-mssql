use crate::Result;
use crate::stream::drain;
use crate::workload::Batch;
use std::net::Ipv4Addr;
use std::path::Path;
use tokio::net::TcpStream;
use tokio_util::compat::{Compat, TokioAsyncWriteCompatExt};

const HOST: Ipv4Addr = Ipv4Addr::LOCALHOST;
const APP: &str = "blood-compare";
const USER: &str = "blood_app";
const DATABASE: &str = "blood_lab";
const PACKET_BYTES: u32 = 8000;

#[derive(Clone, Copy)]
pub enum Driver {
    Tiberius,
    Microsoft,
}

impl Driver {
    pub fn parse(name: &str) -> Result<Self> {
        match name {
            "tiberius" => Ok(Self::Tiberius),
            "mssql-rs" => Ok(Self::Microsoft),
            _ => Err("expected tiberius or mssql-rs"),
        }
    }

    pub fn certificate_setting(self) -> &'static str {
        match self {
            Self::Tiberius => "BLOOD_TEST_ROOT",
            Self::Microsoft => "BLOOD_TEST_CERT",
        }
    }

    pub async fn connect(
        self,
        port: u16,
        password: String,
        certificate: &Path,
    ) -> Result<Connection> {
        if !certificate.is_absolute() || !certificate.is_file() {
            return Err("certificate file");
        }
        match self {
            Self::Tiberius => connect_tiberius(port, password, certificate).await,
            Self::Microsoft => connect_microsoft(port, password, certificate).await,
        }
    }
}

pub enum Connection {
    Tiberius(Box<tiberius::Client<Compat<TcpStream>>>),
    Microsoft {
        client: Box<mssql_rs::Client>,
        connection_id: u128,
    },
}

async fn connect_tiberius(port: u16, password: String, root: &Path) -> Result<Connection> {
    use tiberius::{AuthMethod, Client, Config, EncryptionLevel};
    let mut config = Config::new();
    config.host(HOST);
    config.port(port);
    config.application_name(APP);
    config.database(DATABASE);
    config.packet_size(PACKET_BYTES);
    config.encryption(EncryptionLevel::Strict);
    config.trust_cert_ca_bundle(std::fs::read(root).map_err(|_| "read root")?);
    config.authentication(AuthMethod::sql_server(USER, password));
    let tcp = TcpStream::connect((HOST, port))
        .await
        .map_err(|_| "connect TCP")?;
    tcp.set_nodelay(true).map_err(|_| "TCP no delay")?;
    let client = Client::connect(config, tcp.compat_write())
        .await
        .map_err(|_| "open tiberius")?;
    Ok(Connection::Tiberius(Box::new(client)))
}

async fn connect_microsoft(port: u16, password: String, leaf: &Path) -> Result<Connection> {
    use mssql_rs::{AuthMethod, Client, Config, EncryptionLevel, Transport};
    // Client::connect uses the driver's 8000-byte default packet request.
    // This driver checks the certificate file against the actual leaf.
    let mut config = Config::new();
    config
        .transport(Transport::Tcp)
        .host(HOST.to_string())
        .port(port)
        .application_name(APP)
        .database(DATABASE)
        .encryption(EncryptionLevel::Strict)
        .trust_cert_ca(leaf)
        .authentication(AuthMethod::sql_server(USER, password));
    let mut client = Client::connect(&config)
        .await
        .map_err(|_| "open mssql-rs")?;
    let connection_id = client.inner_mut().client_connection_id().as_u128();
    Ok(Connection::Microsoft {
        client: Box::new(client),
        connection_id,
    })
}

impl Connection {
    pub async fn batch<B: Batch>(&mut self, sql: &str, check: B) -> Result<B::Output> {
        match self {
            Self::Tiberius(client) => {
                let stream = client.simple_query(sql).await.map_err(|_| "start batch")?;
                drain(stream, check).await
            }
            Self::Microsoft { client, .. } => {
                // The row-only stream omits metadata for empty result sets.
                drain(client.simple_query_compat(sql), check).await
            }
        }
    }

    pub async fn close(self) -> Result<()> {
        match self {
            Self::Tiberius(client) => client.close().await.map_err(|_| "close tiberius"),
            Self::Microsoft {
                mut client,
                connection_id,
            } => {
                let inner = client.inner_mut();
                // Transparent recovery replaces the connection's PRELOGIN GUID.
                let recovered = inner.client_connection_id().as_u128() != connection_id;
                inner
                    .close_connection()
                    .await
                    .map_err(|_| "close mssql-rs")?;
                if recovered {
                    return Err("reconnected session");
                }
                Ok(())
            }
        }
    }
}

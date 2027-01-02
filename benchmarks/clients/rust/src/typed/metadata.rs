use super::Kind;
use mssql_rs::ColumnType as M;
use tiberius::ColumnType as T;

pub trait Column {
    fn matches(&self, name: &str, kind: Kind, nullable: bool) -> bool;
}

impl Column for tiberius::Column {
    fn matches(&self, name: &str, kind: Kind, nullable: bool) -> bool {
        self.name() == name && Some(self.column_type()) == kind.tiberius(nullable)
    }
}

impl Column for mssql_rs::Column {
    fn matches(&self, name: &str, kind: Kind, nullable: bool) -> bool {
        self.name() == name
            && self.nullable() == nullable
            && !self.is_identity()
            && !self.is_computed()
            && !self.is_case_sensitive()
            && !self.is_sparse_column_set()
            && !self.is_encrypted()
            && self.multi_part_name().is_none()
            && (self.column_type(), self.byte_length()) == kind.microsoft()
            && self.is_plp() == kind.plp()
            && self.precision() == kind.precision()
            && self.scale() == kind.scale()
            && self.user_type() == kind.user_type()
            && self.collation().map(|c| (c.info, c.sort_id)) == kind.collation()
    }
}

impl Kind {
    // This API exposes only the name and SQL type, without lengths or flags.
    fn tiberius(self, nullable: bool) -> Option<T> {
        use Kind::*;
        Some(match self {
            Bit if nullable => T::Bitn,
            SmallMoney if nullable => T::Money,
            SmallDateTime | DateTime if nullable => T::Datetimen,
            Bit => T::Bit,
            TinyInt => T::Int1,
            SmallInt => T::Int2,
            Int => T::Int4,
            BigInt => T::Int8,
            Real => T::Float4,
            Float => T::Float8,
            Decimal => T::Decimaln,
            Decimal38 => T::Numericn,
            SmallMoney => T::Money4,
            Money => T::Money,
            Date => T::Daten,
            Time => T::Timen,
            DateTime2 => T::Datetime2,
            DateTimeOffset => T::DatetimeOffsetn,
            SmallDateTime => T::Datetime4,
            DateTime => T::Datetime,
            Guid => T::Guid,
            Binary | RowVersion => T::BigBinary,
            Char => T::BigChar,
            NChar => T::NChar,
            VarBinary | BinaryMax => T::BigVarBin,
            VarChar | Utf8 => T::BigVarChar,
            Variant => T::SSVariant,
            Udt => T::Udt,
            Json | Vector => return None,
            LegacyText => T::Text,
            NText => T::NText,
            Image => T::Image,
            Xml => T::Xml,
            UnicodeMax | Label => T::NVarchar,
        })
    }

    fn microsoft(self) -> (M, usize) {
        use Kind::*;
        match self {
            Bit => (M::Bit, 1),
            TinyInt => (M::Int1, 1),
            SmallInt => (M::Int2, 2),
            Int => (M::Int4, 4),
            BigInt => (M::Int8, 8),
            Real => (M::Float4, 4),
            Float => (M::Float8, 8),
            Decimal => (M::Decimaln, 9),
            Decimal38 => (M::Numericn, 17),
            SmallMoney => (M::Money4, 4),
            Money => (M::Money, 8),
            Date => (M::Date, 3),
            Time => (M::Time, 5),
            DateTime2 => (M::Datetime2, 8),
            DateTimeOffset => (M::DatetimeOffset, 10),
            SmallDateTime => (M::Datetime4, 4),
            DateTime => (M::Datetime, 8),
            Guid => (M::Guid, 16),
            Char => (M::Char, 32),
            NChar => (M::NChar, 64),
            RowVersion => (M::Binary, 8),
            Binary => (M::Binary, 32),
            VarBinary => (M::BigVarBin, 256),
            VarChar => (M::Varchar, 256),
            Utf8 => (M::Varchar, 512),
            Variant => (M::Ssvariant, 8009),
            Udt => (M::Udt, 32),
            Json => (M::Json, 0xffff),
            Vector => (M::Vector, 24),
            LegacyText => (M::Text, 0x7fff_ffff),
            NText => (M::NText, 0x7fff_fffe),
            Image => (M::Image, 0x7fff_ffff),
            Xml => (M::Xml, 0xffff),
            BinaryMax => (M::BigVarBin, 0xffff),
            UnicodeMax => (M::NVarchar, 0xffff),
            Label => (M::NVarchar, 128),
        }
    }

    fn plp(self) -> bool {
        matches!(
            self,
            Kind::BinaryMax | Kind::UnicodeMax | Kind::Udt | Kind::Json | Kind::Xml
        )
    }

    fn precision(self) -> Option<u8> {
        match self {
            Self::Decimal => Some(18),
            Self::Decimal38 => Some(38),
            Self::Money => Some(19),
            Self::SmallMoney => Some(10),
            _ => None,
        }
    }

    fn scale(self) -> Option<u8> {
        match self {
            Self::Decimal => Some(4),
            Self::Decimal38 => Some(8),
            Self::Time | Self::DateTime2 | Self::DateTimeOffset => Some(7),
            Self::Vector => Some(0), // float32
            _ => None,
        }
    }

    fn user_type(self) -> u32 {
        match self {
            Self::RowVersion => 0x50,
            Self::Vector => 255,
            _ => 0,
        }
    }

    fn collation(self) -> Option<(u32, u8)> {
        match self {
            Self::Utf8 => Some((0x24d0_0409, 0)),
            Self::Char
            | Self::NChar
            | Self::VarChar
            | Self::LegacyText
            | Self::NText
            | Self::UnicodeMax
            | Self::Label => Some((0x00d0_0409, 52)),
            _ => None,
        }
    }
}

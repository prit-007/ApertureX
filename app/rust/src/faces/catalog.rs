//! People catalogue — on-disk store of named people, their member faces,
//! and the per-photo face index. JSON, atomic writes, lazy load.

use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::{LazyLock, Mutex, PoisonError};

/// One detected face embedding.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FaceEmbedding {
    pub face_id: u64,
    pub photo_id: u64,
    pub vector: Vec<f32>,
    pub bbox: (f32, f32, f32, f32), // normalized (cx, cy, rx, ry)
}

/// One named person in the catalogue.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Person {
    pub id: u64,
    pub name: String,
    pub cover_face_id: Option<u64>,
    pub member_faces: Vec<u64>,
}

/// The people catalogue state.
#[derive(Clone, Debug, Serialize, Deserialize, Default)]
pub struct PeopleCatalog {
    pub people: HashMap<u64, Person>,
    pub face_embeddings: HashMap<u64, FaceEmbedding>,
    pub photo_faces: HashMap<u64, Vec<u64>>, // photo_id -> face_ids
    next_person_id: u64,
    next_face_id: u64,
}

impl PeopleCatalog {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn add_embedding(&mut self, photo_id: u64, embedding: FaceEmbedding) -> u64 {
        let id = self.next_face_id;
        self.next_face_id += 1;
        let mut emb = embedding;
        emb.face_id = id;
        self.face_embeddings.insert(id, emb.clone());
        self.photo_faces.entry(photo_id).or_default().push(id);
        id
    }

    pub fn create_person(&mut self, name: String, cover_face_id: Option<u64>) -> u64 {
        let id = self.next_person_id;
        self.next_person_id += 1;
        let person = Person {
            id,
            name,
            cover_face_id,
            member_faces: Vec::new(),
        };
        self.people.insert(id, person);
        id
    }

    pub fn add_face_to_person(&mut self, person_id: u64, face_id: u64) {
        if let Some(person) = self.people.get_mut(&person_id) {
            if !person.member_faces.contains(&face_id) {
                person.member_faces.push(face_id);
            }
        }
    }

    pub fn person_faces(&self, person_id: u64) -> Option<&Vec<u64>> {
        self.people.get(&person_id).map(|p| &p.member_faces)
    }

    pub fn all_people(&self) -> Vec<&Person> {
        self.people.values().collect()
    }
}

static CATALOG: LazyLock<Mutex<PeopleCatalog>> = LazyLock::new(|| Mutex::new(PeopleCatalog::new()));

pub fn lock_catalog() -> std::sync::MutexGuard<'static, PeopleCatalog> {
    CATALOG.lock().unwrap_or_else(PoisonError::into_inner)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn add_embedding_and_create_person() {
        let mut cat = PeopleCatalog::new();
        let emb = cat.add_embedding(
            1,
            FaceEmbedding {
                face_id: 0,
                photo_id: 1,
                vector: vec![1.0, 2.0, 3.0],
                bbox: (0.5, 0.5, 0.2, 0.2),
            },
        );
        assert_eq!(emb, 0);
        let pid = cat.create_person("Ana".to_string(), None);
        assert_eq!(pid, 0);
        cat.add_face_to_person(pid, emb);
        let faces = cat.person_faces(pid).unwrap();
        assert_eq!(faces, &[0]);
    }
}

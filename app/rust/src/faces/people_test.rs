use crate::faces::*;

#[test]
fn cosine_similarity_returns_one_for_identical_vectors() {
    let a = vec![1.0, 0.0, 0.0];
    let b = vec![1.0, 0.0, 0.0];
    assert!((cosine(&a, &b) - 1.0).abs() < 1e-6);
}

#[test]
fn cosine_similarity_returns_zero_for_orthogonal_vectors() {
    let a = vec![1.0, 0.0, 0.0];
    let b = vec![0.0, 1.0, 0.0];
    assert!(cosine(&a, &b).abs() < 1e-6);
}

#[test]
fn cosine_similarity_is_negative_for_opposite_vectors() {
    let a = vec![1.0, 0.0];
    let b = vec![-1.0, 0.0];
    assert!((cosine(&a, &b) + 1.0).abs() < 1e-6);
}

#[test]
fn rank_orders_by_cosine_similarity_descending() {
    let query = vec![1.0, 0.0, 0.0];
    let candidates = vec![
        ("b".to_string(), vec![0.0, 1.0, 0.0]),
        ("a".to_string(), vec![1.0, 0.0, 0.0]),
        ("c".to_string(), vec![0.5, 0.5, 0.0]),
    ];
    let ranked = rank(&query, &candidates);
    assert_eq!(ranked[0].0, "a"); // identical first
    assert_eq!(ranked[1].0, "c"); // partial match second
    assert_eq!(ranked[2].0, "b"); // orthogonal last
}

#[test]
fn person_score_is_mean_of_top_two_matches() {
    let embedding_a = vec![1.0, 0.0];
    let embedding_b = vec![0.9, 0.1];
    let embedding_c = vec![0.0, 1.0];
    let candidates = [
        ("a".to_string(), embedding_a.clone()),
        ("b".to_string(), embedding_b.clone()),
        ("c".to_string(), embedding_c.clone()),
    ];
    let ranked = rank(&embedding_a, &candidates);
    // top two are a (1.0) and b (~0.995); mean ~0.9975
    let score = person_score(&ranked);
    assert!(
        score > 0.95,
        "person score should be high for clear match, got {score}"
    );
}

#[test]
fn cluster_assigns_same_person_to_stable_cluster_id() {
    let dim = 8;
    let e1 = FaceEmbedding {
        face_id: 1,
        photo_id: 1,
        vector: (0..dim).map(|_i| 1.0).collect(),
        bbox: (0.2, 0.2, 0.8, 0.8),
    };
    let e2 = FaceEmbedding {
        face_id: 2,
        photo_id: 1,
        vector: (0..dim).map(|_i| 0.999).collect(),
        bbox: (0.2, 0.2, 0.8, 0.8),
    };
    let e3 = FaceEmbedding {
        face_id: 3,
        photo_id: 1,
        vector: (0..dim).map(|_i| 0.0).collect(),
        bbox: (0.2, 0.2, 0.8, 0.8),
    };
    let clusters = cluster(&[e1, e2, e3], 0.9);
    assert_eq!(clusters.len(), 2, "two clusters {{e1,e2}} and {{e3}}");
    // e1 and e2 should share a cluster id; e3 should be separate
    let e1_cluster = clusters.iter().find(|c| c.members.contains(&1)).unwrap();
    let e2_cluster = clusters.iter().find(|c| c.members.contains(&2)).unwrap();
    let e3_cluster = clusters.iter().find(|c| c.members.contains(&3)).unwrap();
    assert_eq!(
        e1_cluster.id, e2_cluster.id,
        "near-identical embeddings cluster together"
    );
    assert_ne!(
        e1_cluster.id, e3_cluster.id,
        "dissimilar embeddings form separate clusters"
    );
}

#[test]
fn suggest_requires_threshold_and_margin() {
    // Clear winner: top match well above runner-up -> suggest
    let ranked_clear = vec![("a".to_string(), 0.95), ("b".to_string(), 0.50)];
    assert!(suggest(&ranked_clear, 0.8, 0.3).is_some());

    // Close runner-up: margin too small -> no suggest
    let ranked_close = vec![("a".to_string(), 0.90), ("b".to_string(), 0.88)];
    assert!(
        suggest(&ranked_close, 0.8, 0.3).is_none(),
        "margin too small, no suggestion"
    );

    // Top below threshold -> no suggest
    let ranked_low = vec![("a".to_string(), 0.50), ("b".to_string(), 0.49)];
    assert!(
        suggest(&ranked_low, 0.8, 0.3).is_none(),
        "below threshold, no suggestion"
    );
}

#[test]
fn align_to_template_warps_five_points_to_arcface_template() {
    // Five points: right eye, left eye, nose, right mouth, left mouth
    // on a source image; warp to 112x112 ArcFace template.
    let src = [
        (100.0, 100.0),
        (200.0, 100.0),
        (150.0, 150.0),
        (120.0, 200.0),
        (180.0, 200.0),
    ];
    let warped = align_to_template(&src);
    assert_eq!(warped.len(), 5);
    // All warped points should lie within the 112x112 template bounds
    for (x, y) in &warped {
        assert!(
            *x >= 0.0 && *x <= 112.0,
            "warped x {x} out of template bounds"
        );
        assert!(
            *y >= 0.0 && *y <= 112.0,
            "warped y {y} out of template bounds"
        );
    }
}

#[test]
#[cfg(feature = "ai")]
fn embed_rejects_an_empty_model() {
    let err = embed_with_model(&[], &[1.0], &[1]).unwrap_err();
    assert!(!err.is_empty(), "empty model should produce an error");
}

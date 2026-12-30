(* schelling.ml — modèle de ségrégation de Schelling (TIPE 2007, modernisé).

   Modernise tipe.ml / tipe_ocaml.ml :
   1. stdlib moderne : Random.int, Array.length, Array.iteri, List.hd/tl...
      (random__int / vect_length / list_length ont disparu depuis OCaml 4).
   2. boucle de simulation complète : à chaque génération, les ménages
      insatisfaits déménagent vers un logement vide au hasard, et l'indice
      de ségrégation (fraction moyenne de voisins de même couleur) est mesuré.
   3. bugs corrigés : les nouveaux arrivants sont bornés au nombre de logements
      vides (plus de Random.int 0 / List.hd []), graine reproductible (--seed),
      seuil de satisfaction paramétrable (--seuil) au lieu de seuils codés en dur.
   4. visualisation : rendu texte + export SVG/HTML. Le module Graphics du OCaml
      de 2007 n'est plus fourni par les toolchains Windows modernes, la sortie
      SVG le remplace (ouvrable dans n'importe quel navigateur).

   Compilation (stdlib uniquement, aucune dépendance externe) :
     ocamlopt schelling.ml -o schelling
   Exemple :
     ./schelling --size 40 --gens 60 --seuil 0.5 --seed 42 --html out.html --svg out_svg/
*)

(* ---------------- configuration ---------------- *)

type config = {
  size : int;              (* taille de la grille n x n *)
  init : string;           (* "checker" (quadrillage) ou "random" (aléatoire) *)
  empty_pct : float;       (* pourcentage de logements vidés au départ *)
  arrivals : int;          (* nouveaux arrivants par génération *)
  gens : int;              (* nombre maximal de générations *)
  seuil : float;           (* fraction de voisins de même couleur requise *)
  seed : int option;       (* graine aléatoire (None = auto) *)
  print_every : int;       (* afficher la grille toutes les k générations *)
  svg_dir : string option; (* répertoire de sortie des SVG (un par génération) *)
  html : string option;    (* fichier HTML autonome avec toutes les générations *)
}

let default_config = {
  size = 30; init = "checker"; empty_pct = 10.0; arrivals = 5; gens = 50;
  seuil = 0.5; seed = None; print_every = 0; svg_dir = None; html = None;
}

let parse_args () =
  let c = ref default_config in
  let spec = [
    "--size", Arg.Int (fun n -> c := { !c with size = n }),
      "n   taille de la grille (défaut 30)" ;
    "--init", Arg.String (fun s -> c := { !c with init = s }),
      "checker|random   remplissage initial (défaut checker)" ;
    "--empty-pct", Arg.Float (fun f -> c := { !c with empty_pct = f }),
      "p   pourcentage de logements vidés au départ (défaut 10)" ;
    "--arrivals", Arg.Int (fun k -> c := { !c with arrivals = k }),
      "k   nouveaux arrivants par génération (défaut 5)" ;
    "--gens", Arg.Int (fun g -> c := { !c with gens = g }),
      "g   nombre de générations (défaut 50)" ;
    "--seuil", Arg.Float (fun f -> c := { !c with seuil = f }),
      "f   fraction de voisins de même couleur requise (défaut 0.5)" ;
    "--seed", Arg.Int (fun s -> c := { !c with seed = Some s }),
      "s   graine aléatoire (run reproductible)" ;
    "--print-every", Arg.Int (fun k -> c := { !c with print_every = k }),
      "k   afficher la grille toutes les k générations (défaut 0)" ;
    "--svg", Arg.String (fun d -> c := { !c with svg_dir = Some d }),
      "dir écrire une image SVG par génération dans dir" ;
    "--html", Arg.String (fun f -> c := { !c with html = Some f }),
      "f   écrire une page HTML animée avec toutes les générations dans f" ;
  ] in
  Arg.parse spec (fun s -> raise (Arg.Bad ("option inconnue : " ^ s)))
    "usage : schelling [options]" ;
  let c = !c in
  if c.size < 2 then invalid_arg "size >= 2 requis" ;
  if c.seuil <> c.seuil || c.seuil < 0.0 || c.seuil > 1.0 then
    invalid_arg "seuil dans [0,1] requis" ;
  if c.empty_pct <> c.empty_pct || c.empty_pct < 0.0 || c.empty_pct > 100.0 then
    invalid_arg "empty-pct dans [0,100] requis" ;
  if c.arrivals < 0 then invalid_arg "arrivals >= 0 requis" ;
  if c.gens < 0 then invalid_arg "gens >= 0 requis" ;
  if c.print_every < 0 then invalid_arg "print-every >= 0 requis" ;
  if c.init <> "checker" && c.init <> "random" then invalid_arg "init : checker ou random" ;
  c

(* ---------------- modèle ---------------- *)

(* 0 = logement vide, 1 et 2 = les deux groupes *)
type t = int array array

type generation_result = {
  moves : int;
  unhappy : int;
  empty_homes : int;
}

let make n = Array.make_matrix n n 0

let remplir_alea v =
  Array.iter (fun row -> Array.iteri (fun j _ -> row.(j) <- Random.int 2 + 1) row) v

(* quadrillage d'origine : les 4 coins sont laissés vides *)
let couleur_quadrillage n i j =
  if (i = 0 || i = n - 1) && (j = 0 || j = n - 1) then 0
  else (i + j) mod 2 + 1

let remplir_quadrillage v =
  let n = Array.length v in
  Array.iteri (fun i row ->
    Array.iteri (fun j _ -> row.(j) <- couleur_quadrillage n i j) row) v

(* vide pct % des logements occupés, tirés au hasard (Fisher-Yates partiel) *)
let vider v pct =
  let cells = ref [] in
  Array.iteri (fun i row ->
    Array.iteri (fun j c -> if c <> 0 then cells := (i, j) :: !cells) row) v ;
  let a = Array.of_list !cells in
  let m = Array.length a in
  let k = min m (int_of_float (pct *. float_of_int m /. 100.0)) in
  for t = 0 to k - 1 do
    let r = t + Random.int (m - t) in
    let tmp = a.(t) in a.(t) <- a.(r); a.(r) <- tmp ;
    let (i, j) = a.(t) in v.(i).(j) <- 0
  done

let emplacements_vides v =
  let l = ref [] in
  Array.iteri (fun i row ->
    Array.iteri (fun j c -> if c = 0 then l := (i, j) :: !l) row) v ;
  Array.of_list !l

type vacancies = {
  cells : (int * int) array;
  mutable length : int;
}

let vacancies_of_ville v =
  let cells = emplacements_vides v in
  { cells; length = Array.length cells }

(* retire l'élément d'indice i (échange avec le dernier) *)
let remove_at v i =
  let last = v.length - 1 in
  v.cells.(i) <- v.cells.(last) ;
  v.length <- last

let take_random v =
  let i = Random.int v.length in
  let cell = v.cells.(i) in
  remove_at v i ;
  cell

let take_random_for_move v source =
  let i = Random.int v.length in
  let last = v.length - 1 in
  let cell = v.cells.(i) in
  v.cells.(i) <- v.cells.(last) ;
  v.cells.(last) <- source ;
  cell

(* k nouveaux arrivants placés au hasard dans des logements vides.
   k est borné au nombre de logements vides : plus de plantage. *)
let nouveaux_arrivants v k =
  let empties = vacancies_of_ville v in
  let k = min k empties.length in
  for _ = 1 to k do
    let (i, j) = take_random empties in
    v.(i).(j) <- Random.int 2 + 1
  done

(* (total, mêmes) parmi les 8 voisins, la cellule elle-même exclue *)
let compte_voisins v i j =
  let n = Array.length v in
  let c = v.(i).(j) in
  let total = ref 0 and same = ref 0 in
  for di = -1 to 1 do
    for dj = -1 to 1 do
      if di <> 0 || dj <> 0 then begin
        let a = i + di and b = j + dj in
        if a >= 0 && a < n && b >= 0 && b < n && v.(a).(b) <> 0 then begin
          incr total ;
          if v.(a).(b) = c then incr same
        end
      end
    done
  done ;
  (!total, !same)

(* satisfait si la fraction de voisins de même couleur >= seuil
   (un ménage sans voisin est satisfait, comme dans le code de 2007) *)
let satisfait seuil v i j =
  let (total, same) = compte_voisins v i j in
  total = 0 || Float.of_int same /. Float.of_int total >= seuil

(* indice de ségrégation : moyenne, sur les logements occupés, de la
   fraction de voisins de même couleur ; les logements sans voisin occupé
   comptent pour 0 *)
let indice_segregation v =
  let sum = ref 0.0 and cnt = ref 0 in
  Array.iteri (fun i row ->
    Array.iteri (fun j c ->
      if c <> 0 then begin
        incr cnt ;
        let (t, s) = compte_voisins v i j in
        if t > 0 then sum := !sum +. Float.of_int s /. Float.of_int t
      end) row) v ;
  if !cnt = 0 then 0.0 else !sum /. float_of_int !cnt

let nb_occupes v =
  let c = ref 0 in
  Array.iter (fun row -> Array.iter (fun x -> if x <> 0 then incr c) row) v ;
  !c

(* une génération : arrivées, puis déménagement des insatisfaits vers un
   logement vide au hasard. Renvoie les compteurs nécessaires pour décider
   si la simulation est terminée. *)
let generation seuil arrivals v =
  nouveaux_arrivants v arrivals ;
  let unhappy = ref [] in
  Array.iteri (fun i row ->
    Array.iteri (fun j c ->
      if c <> 0 && not (satisfait seuil v i j) then unhappy := (i, j) :: !unhappy) row) v ;
  let u = Array.of_list !unhappy in
  let m = Array.length u in
  for t = 0 to m - 2 do (* mélange de Fisher-Yates *)
    let r = t + Random.int (m - t) in
    let tmp = u.(t) in u.(t) <- u.(r); u.(r) <- tmp
  done ;
  let empties = vacancies_of_ville v in
  let moves = ref 0 in
  Array.iter (fun (i, j) ->
    if empties.length > 0 then begin
      let (a, b) = take_random_for_move empties (i, j) in
      v.(a).(b) <- v.(i).(j) ;
      v.(i).(j) <- 0 ;
      incr moves
    end) u ;
  { moves = !moves; unhappy = m; empty_homes = empties.length }

(* ---------------- affichage ---------------- *)

let afficher v =
  Array.iter (fun row ->
    print_string "| " ;
    Array.iteri (fun j c ->
      print_string (if c = 0 then "." else string_of_int c) ;
      if j < Array.length row - 1 then print_string " ") row ;
    print_string " |\n") v

let couleur_cell c =
  if c = 1 then "#d62728"        (* rouge  : groupe 1 *)
  else if c = 2 then "#1f77b4"   (* bleu   : groupe 2 *)
  else "#f0f0f0"                 (* gris   : vide     *)

let svg_of_ville v =
  let n = Array.length v in
  let cell = max 2 (600 / n) in
  let w = cell * n in
  let b = Buffer.create 8192 in
  Buffer.add_string b
    (Printf.sprintf
       "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d' shape-rendering='crispEdges'>"
       w w w w) ;
  Array.iteri (fun i row ->
    Array.iteri (fun j c ->
      Buffer.add_string b
        (Printf.sprintf "<rect x='%d' y='%d' width='%d' height='%d' fill='%s'/>"
           (j * cell) (i * cell) cell cell (couleur_cell c))) row) v ;
  Buffer.add_string b "</svg>" ;
  Buffer.contents b

let ensure_dir d =
  if Sys.file_exists d then begin
    if not (Sys.is_directory d) then
      failwith (Printf.sprintf "chemin de sortie non dossier : %s" d)
  end else begin
    let quoted = Filename.quote d in
    let cmd = if Sys.os_type = "Win32"
      then Printf.sprintf "mkdir %s" quoted
      else Printf.sprintf "mkdir -p %s" quoted in
    let status = Sys.command cmd in
    if status <> 0 then
      failwith (Printf.sprintf "création impossible de %s (code %d)" d status)
  end

let write_svg dir g svg =
  ensure_dir dir ;
  let oc = open_out (Filename.concat dir (Printf.sprintf "gen_%04d.svg" g)) in
  output_string oc svg ;
  close_out oc

(* page HTML autonome : toutes les générations en SVG inline + petit lecteur JS *)
let write_html path titre frames =
  let oc = open_out path in
  output_string oc
    "<!doctype html><html><head><meta charset='utf-8'><title>" ;
  output_string oc titre ;
  output_string oc
    "</title><style>body{font-family:monospace} .frame{display:none} #bar{margin:8px 0}</style></head><body>" ;
  output_string oc ("<h3>" ^ titre ^ "</h3><div id='bar'>") ;
  output_string oc
    "<button onclick='show(cur-1)'>&lt; prev</button> <button onclick='show(cur+1)'>next &gt;</button> <button onclick='play()'>play</button> <span id='lbl'></span></div><div id='stage'></div>" ;
  List.iteri (fun _ (g, (moves, seg, svg)) ->
    output_string oc
      (Printf.sprintf "<div class='frame' id='f%d'>%s<p>gen %d — demenagements %d — segregation %.3f</p></div>"
         g svg g moves seg)) frames ;
  output_string oc ("<script>var cur=0,n=" ^ string_of_int (List.length frames) ^ ",timer=null;") ;
  output_string oc
    "function show(k){cur=(k%n+n)%n;var f=document.getElementsByClassName('frame');for(var i=0;i<n;i++)f[i].style.display=(i==cur)?'block':'none';document.getElementById('lbl').textContent=(cur+1)+'/'+n;}" ;
  output_string oc
    "function play(){if(timer){clearInterval(timer);timer=null;}else{timer=setInterval(function(){show(cur+1)},400);}}" ;
  output_string oc "show(0);</script></body></html>" ;
  close_out oc

(* ---------------- programme principal ---------------- *)

let () =
  let cfg = parse_args () in
  (match cfg.seed with Some s -> Random.init s | None -> Random.self_init ()) ;
  let v = make cfg.size in
  (if cfg.init = "random" then remplir_alea v else remplir_quadrillage v) ;
  vider v cfg.empty_pct ;
  Printf.printf "Schelling : grille %dx%d, init=%s, vides=%.0f%%, arrivants/gen=%d, seuil=%.2f, seed=%s\n"
    cfg.size cfg.size cfg.init cfg.empty_pct cfg.arrivals cfg.seuil
    (match cfg.seed with Some s -> string_of_int s | None -> "auto") ;
  let frames = ref [] in
  let stats g moves =
    let seg = indice_segregation v in
    let svg =
      if cfg.svg_dir <> None || cfg.html <> None then Some (svg_of_ville v)
      else None
    in
    Printf.printf "gen %3d  demenagements=%3d  segregation=%.3f  occupes=%d/%d\n"
      g moves seg (nb_occupes v) (cfg.size * cfg.size) ;
    (match cfg.svg_dir, svg with
     | Some d, Some svg -> write_svg d g svg
     | _ -> ()) ;
    (match cfg.html, svg with
     | Some _, Some svg -> frames := (g, (moves, seg, svg)) :: !frames
     | _ -> ())
  in
  stats 0 0 ;
  if cfg.print_every > 0 then afficher v ;
  let rec loop g =
    if g > cfg.gens then ()
    else begin
      let result = generation cfg.seuil cfg.arrivals v in
      stats g result.moves ;
      if cfg.print_every > 0 && g mod cfg.print_every = 0 then afficher v ;
      if result.empty_homes = 0 then
        Printf.printf "grille pleine : plus de logements vides (gen %d)\n" g
      else if result.unhappy = 0 && cfg.arrivals = 0 then
        Printf.printf "équilibre atteint (gen %d)\n" g
      else loop (g + 1)
    end
  in
  loop 1 ;
  (match cfg.html with
   | Some f ->
     write_html f "Schelling — ségrégation" (List.rev !frames) ;
     Printf.printf "page HTML écrite dans %s\n" f
   | None -> ()) ;
  afficher v

# JDM Drift 3D (Godot 4.8 — Android)

Jogo 3D mobile de drift com carro estilo japonês (JDM) rodando em circuito noturno inspirado em Tóquio/Wangan, compilado automaticamente para **Android `.apk`** via GitHub Actions.

## Recursos Visuais Implementados

1. **Instanciamento (`MultiMeshInstance3D`):** Centenas de guard-rails, fachadas de tijolo, prédios iluminados, postes de luz, placas japonesas em neon, máquinas de venda automática e balizadores com pouquíssimas draw calls para rodar liso no celular.
2. **Texturas PBR (Albedo + Normal + Roughness):** Tijolo envelhecido nas fachadas, metal corrugado com ferrugem nos guard-rails/escapamento, micro-riscos na lataria metálica do carro e asfalto molhado com poças.
3. **Reflexo Planar em tempo real:** `SubViewport` + câmera espelhada no plano `y = 0` alimentando o shader do asfalto molhado (`shaders/planar_wet_asphalt.gdshader`), refletindo placas, postes e lanternas como espelho nas poças.
4. **Brilho Emissivo (HDR + Bloom):** Placas japonesas em Katakana/Kanji (`ドリフト`, `湾岸夜速`, `ラメン`, `峠速ド`), lanternas traseiras quádruplas estilo Skyline que intensificam no freio/drift, neon inferior e chamas no escapamento.
5. **Luz Volumétrica:** Feixes de luz 3D no ar nos postes da rua (instanciados) e nos faróis do carro (`shaders/volumetric_beam.gdshader`) com bordas suavizadas por Fresnel e névoa animada.
6. **Correção de Cor Cinematográfica:** Tonemapping **ACES Filmic** + LUT cinematográfico (`assets/textures/cinema_lut.png`) com sombras azul-petróleo e realces quentes + vinheta dinâmica de cinema.

## Como baixar e instalar o APK no celular

1. Abra a aba **Releases** deste repositório e toque em **`JDM-Drift-3D.apk`** para baixar direto (sem precisar descompactar).
2. Toque no arquivo baixado no Android e permita "Instalar apps desconhecidos" se solicitado.
3. Gire o celular para a horizontal e acelere!

## Controles na tela (Multitouch)
- **Esquerda (`◀` / `▶`):** Direção
- **Direita (`GAS` / `DRIFT` / `RÉ-FREIO`):** Acelerador, freio de mão para iniciar drift e ré/freio
- **Topo direito:** `CAM` (3 câmeras), `COR` (5 pinturas JDM + neon), `SOM` (ligar/mutar) e `RESET`

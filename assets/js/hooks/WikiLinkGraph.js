export const WikiLinkGraph = {
  async mounted() {
    this.container = this.el.querySelector("[data-graph-canvas]")
    this.error = this.el.querySelector("[data-graph-error]")
    this.disposed = false

    try {
      const libraries = await Promise.all([
        import("graphology"),
        import("sigma"),
        import("sigma/rendering"),
      ])
      if (this.disposed) return
      this.libraries = libraries
    } catch (error) {
      if (!this.disposed) this.showError(error)
      return
    }

    this.updateGraph()

    this.themeObserver = new MutationObserver(() => this.updateGraph())
    this.themeObserver.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-theme"],
    })
  },

  updated() {
    if (this.libraries && this.graphData !== this.el.dataset.graph) this.updateGraph()
  },

  destroyed() {
    this.disposed = true
    this.themeObserver?.disconnect()
    this.renderer?.kill()
  },

  updateGraph() {
    this.graphData = this.el.dataset.graph
    const [{ DirectedGraph }, { default: Sigma, DEFAULT_STYLES }, { extremityArrow, extremityBar, layerPlain, pathLine }] = this.libraries

    try {
      const { home_id: home, nodes, edges } = JSON.parse(this.graphData)
      const { positions, radius } = layout(nodes, edges, home)
      const colors = getComputedStyle(this.el)
      const labelColor = colors.getPropertyValue("--graph-label").trim()
      const graph = new DirectedGraph()

      for (const { id, title, kind } of Object.values(nodes)) {
        graph.addNode(id, {
          ...positions.get(id),
          label: title,
          color: colors.getPropertyValue(`--${kind}`).trim(),
          labelColor,
          mutedLabelColor: `${labelColor}cc`, // 80% alpha for the theme’s hex color.
          size: id === home ? 9 : 5,
        })
      }

      for (const [source, target] of edges) graph.addDirectedEdge(source, target)

      this.container.hidden = false
      this.error.hidden = true

      if (this.renderer) {
        this.renderer.setGraph(graph)
      } else {
        this.renderer = new Sigma(graph, this.container, {
          settings: {
            itemSizesReference: "screen",
            labelRenderedSizeThreshold: 3,
            nodeLabelEvents: "extend",
          },
          primitives: {
            edges: {
              paths: [pathLine()],
              extremities: [
                extremityArrow({ lengthRatio: 10, widthRatio: 6 }),
                extremityBar({ lengthRatio: 1, widthRatio: 1 }),
              ],
              layers: [layerPlain()
              ]
            },
          },
          styles: {
            nodes: [
              DEFAULT_STYLES.nodes,
              {
                opacity: { whenState: "isHovered", then: 1, else: 0.8 },
                labelColor: {
                  whenState: "isHovered",
                  then: { attribute: "labelColor" },
                  else: { attribute: "mutedLabelColor" },
                },
                labelRotationAlignment: "viewport",
                labelBackgroundColor: { attribute: "labelBackgroundColor" },
                labelBackgroundPadding: 3,
                backdropVisibility: "hidden",
                cursor: "pointer",
              },
            ],
            edges: [
              DEFAULT_STYLES.edges,
              { head: "arrow", tail: "bar", color: "#8794a8", opacity: 0.55 },
            ],
          },
        })
        this.renderer.getCamera().setState({ angle: Math.PI / 3 })
        this.renderer.on("clickNode", ({ node }) => this.pushEvent(this.el.dataset.openEvent, { id: node }))
      }

      const extent = [-radius, radius]
      this.renderer.setCustomBBox({ x: extent, y: extent })
      this.renderer.refresh()
    } catch (error) {
      this.showError(error)
    }
  },

  showError(error) {
    this.renderer?.kill()
    this.renderer = null
    this.container.hidden = true
    this.error.hidden = false
    console.warn("Could not render Wiki link graph", error)
  },
}

// Measure distance in both directions while keeping the rendered edges directed.
function layout(nodes, edges, home) {
  const neighbors = new Map(Object.keys(nodes).map(id => [id, []]))
  for (const [source, target] of edges) {
    neighbors.get(source).push(target)
    neighbors.get(target).push(source)
  }

  const rings = home ? [[home]] : []
  const visited = new Set(home ? [home] : [])
  const parents = new Map()
  for (let distance = 0; distance < rings.length; distance++) {
    const next = []
    for (const id of rings[distance]) {
      for (const neighbor of neighbors.get(id)) {
        if (visited.has(neighbor)) continue
        visited.add(neighbor)
        parents.set(neighbor, id)
        next.push(neighbor)
      }
    }
    if (next.length > 0) rings.push(next)
  }

  const disconnected = Object.keys(nodes).filter(id => !visited.has(id))
  if (disconnected.length > 0) rings.push(disconnected)

  const positions = new Map()
  const angles = new Map()
  if (home) positions.set(home, { x: 0, y: 0 })
  let radius = 0

  for (const ring of home ? rings.slice(1) : rings) {
    radius = Math.max(radius + 2, ring.length / Math.PI)
    ring.sort((left, right) => nodes[left].title.localeCompare(nodes[right].title) || left.localeCompare(right))
    for (const [id, angle] of ringAngles(ring, parents, angles)) {
      angles.set(id, angle)
      positions.set(id, { x: radius * Math.cos(angle), y: radius * Math.sin(angle) })
    }
  }

  return { positions, radius: Math.max(1, radius) }
}

function ringAngles(ring, parents, angles) {
  const turn = 2 * Math.PI
  if (!angles.has(parents.get(ring[0]))) {
    return ring.map((id, index) => [id, turn * index / ring.length])
  }

  const childrenByParent = new Map()
  for (const id of ring) {
    const parent = parents.get(id)
    if (!childrenByParent.has(parent)) childrenByParent.set(parent, [])
    childrenByParent.get(parent).push(id)
  }

  const branches = Array.from(childrenByParent, ([parent, children]) => ({
    angle: (angles.get(parent) + turn) % turn,
    children,
  })).sort((left, right) => left.angle - right.angle)

  return branches.flatMap(({ angle, children }, index) => {
    const previous = branches[index - 1]?.angle ?? branches.at(-1).angle - turn
    const next = branches[index + 1]?.angle ?? branches[0].angle + turn
    const halfWidth = Math.min(Math.PI / 3, (angle - previous) / 2, (next - angle) / 2)

    return children.map((id, childIndex) => {
      const offset = halfWidth * (2 * (childIndex + 1) / (children.length + 1) - 1)
      return [id, angle + offset]
    })
  })
}
